// GTK owns the window and main loop. The managed host owns the library, RPC token
// validation, export files and save-before-close state.
#define _GNU_SOURCE
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <gio/gunixinputstream.h>
#include <glib/gstdio.h>
#include <glib-unix.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef void (*RequestHandler)(const char *);
typedef void (*Notify)(void);
typedef void (*PrintResult)(int);
static const char desk_page[] = "inkrail://desk/index.html";

static GtkWindow *window;
static WebKitWebView *view;
static int ui_fd = -1;
static char *start_uri;
static const char *smoke_dir;
static guint smoke_html_exports;
static RequestHandler on_request;
static Notify on_close;
static guint close_timer;
static Notify close_timeout;
static gboolean loading = TRUE;
static int exit_status;
static gint running;
static gboolean has_input, input_after_marker;
static gboolean move_button_down;
static guint32 move_time;
static double move_x, move_y;
static guint fence_serial, waiting_fence, fence_timer;

void inkrail_error(const char *text);
void inkrail_quit(void);
void inkrail_eval(const char *js);
int inkrail_discard(void);

static const char *content_type(const char *name)
{
    const char *ext = strrchr(name, '.');
    if (!ext) return NULL;
    if (!strcmp(ext, ".js")) return "text/javascript";
    if (!strcmp(ext, ".html")) return "text/html";
    if (!strcmp(ext, ".css")) return "text/css";
    if (!strcmp(ext, ".txt")) return "text/plain";
    if (!strcmp(ext, ".png")) return "image/png";
    if (!strcmp(ext, ".webp")) return "image/webp";
    if (!strcmp(ext, ".json")) return "application/json";
    if (!strcmp(ext, ".bin")) return "application/octet-stream";
    if (!strcmp(ext, ".wav")) return "audio/wav";
    if (!strcmp(ext, ".mp3")) return "audio/mpeg";
    if (!strcmp(ext, ".woff2")) return "font/woff2";
    return NULL;
}

// Keep every lookup relative to the opened bundle, including intermediate
// directories. Stream large assets into WebKit without copying them into .NET.
static int open_asset(const char *path)
{
    g_auto(GStrv) parts = g_strsplit(path, "/", -1);
    int fd = dup(ui_fd);
    for (guint i = 0; fd >= 0 && parts[i]; i++) {
        const char *part = parts[i];
        if (!*part || part[0] == '.') {
            close(fd);
            return -1;
        }
        int next = openat(fd, part, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK |
                                  (parts[i + 1] ? O_DIRECTORY : 0));
        close(fd);
        fd = next;
    }
    return fd;
}

static void serve_asset(WebKitURISchemeRequest *request, gpointer unused)
{
    (void)unused;
    g_autoptr(GUri) uri = g_uri_parse(webkit_uri_scheme_request_get_uri(request), G_URI_FLAGS_NONE, NULL);
    const char *path = uri ? g_uri_get_path(uri) : NULL;
    const char *type = path ? content_type(path) : NULL;
    if (type && *path == '/' && !g_strcmp0(g_uri_get_host(uri), "desk") &&
        !g_uri_get_userinfo(uri) && g_uri_get_port(uri) == -1 && !g_uri_get_query(uri)) {
        int fd = open_asset(path + 1);
        if (fd >= 0) {
            struct stat info;
            if (fstat(fd, &info) == 0 && S_ISREG(info.st_mode)) {
                g_autoptr(GInputStream) stream = g_unix_input_stream_new(fd, TRUE);
                WebKitURISchemeResponse *response = webkit_uri_scheme_response_new(stream, info.st_size);
                webkit_uri_scheme_response_set_content_type(response, type);
                // fetch() checks Response.ok for audio samples and letter templates.
                webkit_uri_scheme_response_set_status(response, 200, "OK");
                webkit_uri_scheme_request_finish_with_response(request, response);
                g_object_unref(response);
                return;
            }
            close(fd);
        }
    }
    g_autoptr(GError) error = g_error_new_literal(G_IO_ERROR, G_IO_ERROR_NOT_FOUND, "Desk asset unavailable");
    webkit_uri_scheme_request_finish_error(request, error);
}

static gboolean is_desk(const char *uri)
{
    return uri && (!strcmp(uri, start_uri) || !strcmp(uri, desk_page));
}

static gboolean navigation(WebKitWebView *browser, WebKitPolicyDecision *decision,
                           WebKitPolicyDecisionType kind, gpointer unused)
{
    (void)browser; (void)unused;
    if (kind == WEBKIT_POLICY_DECISION_TYPE_RESPONSE) {
        WebKitResponsePolicyDecision *response = WEBKIT_RESPONSE_POLICY_DECISION(decision);
        if (webkit_response_policy_decision_is_mime_type_supported(response)) return FALSE;
    } else if (kind == WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION && loading) {
        WebKitNavigationAction *action = webkit_navigation_policy_decision_get_navigation_action(
            WEBKIT_NAVIGATION_POLICY_DECISION(decision));
        const char *url = webkit_uri_request_get_uri(webkit_navigation_action_get_request(action));
        if (is_desk(url)) return FALSE;
    }
    webkit_policy_decision_ignore(decision);
    return TRUE;
}

static gboolean deny_permission(WebKitWebView *browser, WebKitPermissionRequest *request, gpointer unused)
{
    (void)browser; (void)unused;
    webkit_permission_request_deny(request);
    return TRUE;
}

static void cancel_download(WebKitWebContext *context, WebKitDownload *download, gpointer unused)
{
    (void)context; (void)unused;
    webkit_download_cancel(download);
}

static void history_action(GSimpleAction *action, GVariant *parameter, gpointer unused)
{
    (void)parameter; (void)unused;
    gboolean undo = !strcmp(g_action_get_name(G_ACTION(action)), "undo");
    // The letter editor maintains its own history and handles beforeinput.
    // Ordinary text fields keep WebKit's native editing history.
    const char *type = undo ? "historyUndo" : "historyRedo";
    g_autofree char *js = g_strdup_printf(
        "if (document.activeElement?.matches('.ink-editor')) {"
        "document.activeElement.dispatchEvent(new InputEvent('beforeinput',"
        "{inputType:'%s',bubbles:true,cancelable:true}));"
        "} else {document.execCommand('%s')}", type, undo ? "undo" : "redo");
    inkrail_eval(js);
}

static gboolean edit_menu(WebKitWebView *browser, WebKitContextMenu *menu, GdkEvent *event,
                          WebKitHitTestResult *hit, gpointer unused)
{
    (void)browser; (void)event; (void)unused;
    for (guint i = webkit_context_menu_get_n_items(menu); i > 0; i--) {
        WebKitContextMenuItem *item = webkit_context_menu_get_item_at_position(menu, i - 1);
        switch (webkit_context_menu_item_get_stock_action(item)) {
        case WEBKIT_CONTEXT_MENU_ACTION_COPY:
        case WEBKIT_CONTEXT_MENU_ACTION_CUT:
        case WEBKIT_CONTEXT_MENU_ACTION_PASTE:
        case WEBKIT_CONTEXT_MENU_ACTION_PASTE_AS_PLAIN_TEXT:
        case WEBKIT_CONTEXT_MENU_ACTION_SELECT_ALL:
        case WEBKIT_CONTEXT_MENU_ACTION_DELETE:
        case WEBKIT_CONTEXT_MENU_ACTION_INSERT_EMOJI:
            break;
        default:
            webkit_context_menu_remove(menu, item);
        }
    }
    if (webkit_hit_test_result_context_is_editable(hit)) {
        const char *commands[] = {"undo", "redo"};
        const char *labels[] = {"Undo", "Redo"};
        for (guint i = 0; i < G_N_ELEMENTS(commands); i++) {
            g_autoptr(GSimpleAction) action = g_simple_action_new(commands[i], NULL);
            g_signal_connect(action, "activate", G_CALLBACK(history_action), NULL);
            WebKitContextMenuItem *item = webkit_context_menu_item_new_from_gaction(G_ACTION(action), labels[i], NULL);
            webkit_context_menu_insert(menu, item, i);
        }
    }
    return webkit_context_menu_get_n_items(menu) == 0;
}

static gboolean deliver_request(gpointer json)
{
    if (view && is_desk(webkit_web_view_get_uri(view)))
        on_request(json);
    return G_SOURCE_REMOVE;
}

static void receive(WebKitUserContentManager *manager, WebKitJavascriptResult *result, gpointer unused)
{
    (void)manager; (void)unused;
    if (!view || !is_desk(webkit_web_view_get_uri(view))) return;
    JSCValue *value = webkit_javascript_result_get_js_value(result);
    if (jsc_value_is_string(value)) {
        // A modal GTK dialog may run a nested loop. Leave WebKit's signal
        // handler before calling the host, keeping the incoming messages FIFO.
        g_idle_add_full(G_PRIORITY_DEFAULT, deliver_request, jsc_value_to_string(value), g_free);
    }
}

// WebKit forwards one keyboard event at a time to its renderer. An evaluation
// on the main frame can overtake keys that GTK has already accepted. Append a
// harmless key to the same WebKit input queue and wait for the document to
// acknowledge it before disabling the editor or asking it to save.
// Each synthetic key *release* carries its generation in a Unicode private-use
// code point. It cannot insert text. An obsolete reply after a cancelled close
// is ignored when the active generation has changed.
#define FIRST_MARKER 0xf0000u
#define MARKER_COUNT 0xfffeu
static const char fence_script[] =
    "addEventListener('keyup',event=>{"
    "if(!event.isTrusted || !event.ctrlKey || !event.altKey || !event.shiftKey || event.code!=='Unidentified') return;"
    "const marker=event.key.codePointAt(0)-0xf0000;"
    "if(marker<0 || marker>=0xfffe || !Number.isInteger(marker)) return;"
    "event.stopImmediatePropagation();window.webkit.messageHandlers.inkrailClose.postMessage(marker+1);"
    "},true)";

static gboolean record_input(GtkWidget *widget, GdkEvent *event, gpointer unused)
{
    (void)widget; (void)unused;
    if (event->type == GDK_BUTTON_PRESS && event->button.button == GDK_BUTTON_PRIMARY) {
        move_button_down = TRUE;
        move_time = event->button.time;
        move_x = event->button.x_root;
        move_y = event->button.y_root;
    } else if ((event->type == GDK_BUTTON_RELEASE && event->button.button == GDK_BUTTON_PRIMARY) ||
               event->type == GDK_GRAB_BROKEN) {
        move_button_down = FALSE;
    }
    if (event->type == GDK_KEY_PRESS || event->type == GDK_BUTTON_PRESS ||
        event->type == GDK_BUTTON_RELEASE || event->type == GDK_TOUCH_END ||
        (event->type == GDK_KEY_RELEASE && !event->key.send_event)) {
        has_input = TRUE;
        if (waiting_fence) input_after_marker = TRUE;
    }
    return FALSE;
}

static void send_fence(void)
{
    GtkWidget *widget = GTK_WIDGET(view);
    GdkDisplay *display = gtk_widget_get_display(widget);
    GdkSeat *seat = gdk_display_get_default_seat(display);
    GdkDevice *keyboard = seat ? gdk_seat_get_keyboard(seat) : NULL;
    GdkWindow *surface = gtk_widget_get_window(widget);
    if (!surface || !keyboard) return; // The watchdog offers to keep writing.
    GdkEvent *event = gdk_event_new(GDK_KEY_RELEASE);
    event->key.window = g_object_ref(surface);
    event->key.send_event = TRUE;
    event->key.time = GDK_CURRENT_TIME;
    event->key.state = GDK_CONTROL_MASK | GDK_MOD1_MASK | GDK_SHIFT_MASK;
    event->key.keyval = gdk_unicode_to_keyval(FIRST_MARKER + waiting_fence - 1);
    gdk_event_set_device(event, keyboard);
    gtk_widget_event(widget, event);
    gdk_event_free(event);
}

static gboolean fence_expired(gpointer unused)
{
    (void)unused;
    fence_timer = 0;
    waiting_fence = 0;
    if (inkrail_discard()) inkrail_quit();
    else if (view) gtk_widget_grab_focus(GTK_WIDGET(view));
    return G_SOURCE_REMOVE;
}

static void append_fence(void)
{
    fence_serial = fence_serial % MARKER_COUNT + 1;
    waiting_fence = fence_serial;
    input_after_marker = FALSE;
    fence_timer = g_timeout_add_seconds(12, fence_expired, NULL);
    send_fence();
}

static void finish_fence(WebKitUserContentManager *manager, WebKitJavascriptResult *result, gpointer unused)
{
    (void)manager; (void)unused;
    JSCValue *value = webkit_javascript_result_get_js_value(result);
    if (!view || !is_desk(webkit_web_view_get_uri(view)) || !waiting_fence ||
        !jsc_value_is_number(value) || jsc_value_to_double(value) != waiting_fence) return;
    g_source_remove(fence_timer);
    fence_timer = 0;
    waiting_fence = 0;
    if (input_after_marker) append_fence();
    else on_close();
}

static void close_after_input(void)
{
    if (waiting_fence) return;
    if (!view || loading || !has_input || !gtk_widget_get_sensitive(GTK_WIDGET(view))) {
        on_close();
        return;
    }
    append_fence();
}

static void evaluated(GObject *browser, GAsyncResult *result, gpointer unused)
{
    (void)unused;
    g_autoptr(GError) error = NULL;
    JSCValue *value = webkit_web_view_evaluate_javascript_finish(WEBKIT_WEB_VIEW(browser), result, &error);
    if (value) g_object_unref(value);
    if (error && window && !exit_status) {
        exit_status = 1;
        g_printerr("Inkrail desk: %s\n", error->message);
        inkrail_error("The writing desk stopped responding. Reopen Inkrail to return to your last saved letter.");
        inkrail_quit();
    }
}

static gboolean evaluate(gpointer js)
{
    if (view && is_desk(webkit_web_view_get_uri(view)))
        webkit_web_view_evaluate_javascript(view, js, -1, NULL, NULL, NULL, evaluated, NULL);
    return G_SOURCE_REMOVE;
}

void inkrail_eval(const char *js)
{
    if (g_atomic_int_get(&running))
        g_idle_add_full(G_PRIORITY_DEFAULT, evaluate, g_strconcat(js, "\n;void 0", NULL), g_free);
}

void inkrail_sensitive(int enabled)
{
    if (!view) return;
    gtk_widget_set_sensitive(GTK_WIDGET(view), enabled != 0);
    if (enabled) gtk_widget_grab_focus(GTK_WIDGET(view));
}

static gboolean on_timeout(gpointer unused)
{
    (void)unused;
    close_timer = 0;
    Notify callback = close_timeout;
    close_timeout = NULL;
    if (callback) callback();
    return G_SOURCE_REMOVE;
}

void inkrail_close_timer(int ms, Notify expired)
{
    if (close_timer) {
        g_source_remove(close_timer);
        close_timer = 0;
    }
    close_timeout = expired;
    if (ms > 0 && expired) close_timer = g_timeout_add((guint)ms, on_timeout, NULL);
}

static gboolean stop_loop(gpointer unused)
{
    (void)unused;
    if (window) gtk_widget_destroy(GTK_WIDGET(window));
    return G_SOURCE_REMOVE;
}

void inkrail_quit(void)
{
    if (g_atomic_int_get(&running)) g_idle_add_full(G_PRIORITY_DEFAULT, stop_loop, NULL, NULL);
}

static gboolean delete_window(GtkWidget *widget, GdkEvent *event, gpointer unused)
{
    (void)widget; (void)event; (void)unused;
    close_after_input();
    return TRUE;
}

static gboolean terminate_session(gpointer unused)
{
    (void)unused;
    if (window) close_after_input();
    return G_SOURCE_CONTINUE;
}

static gboolean is_fullscreen(void)
{
    GdkWindow *surface = gtk_widget_get_window(GTK_WIDGET(window));
    return surface && (gdk_window_get_state(surface) & GDK_WINDOW_STATE_FULLSCREEN);
}

static void toggle_fullscreen(void)
{
    if (is_fullscreen()) gtk_window_unfullscreen(window);
    else gtk_window_fullscreen(window);
}

static gboolean fullscreen_key(GtkWidget *widget, GdkEventKey *event, gpointer unused)
{
    (void)widget; (void)unused;
    if (event->keyval != GDK_KEY_F11) return FALSE;
    toggle_fullscreen();
    return TRUE;
}

static gboolean window_state_changed(GtkWidget *widget, GdkEventWindowState *event, gpointer unused)
{
    (void)widget; (void)unused;
    if (event->changed_mask & (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN)) {
        g_autofree char *js = g_strdup_printf(
            "window.dispatchEvent(new CustomEvent('inkrail-window-state',{detail:{maximized:%s,fullscreen:%s}}))",
            event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED ? "true" : "false",
            event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN ? "true" : "false");
        inkrail_eval(js);
    }
    return FALSE;
}

// Called on GTK's main loop. The compositor receives the coordinates and time
// of the real button press when the desk background is dragged.
int inkrail_window_action(const char *action)
{
    if (!window) return -1;
    if (!strcmp(action, "minimize")) gtk_window_iconify(window);
    else if (!strcmp(action, "maximize")) {
        if (!is_fullscreen()) {
            if (gtk_window_is_maximized(window)) gtk_window_unmaximize(window);
            else gtk_window_maximize(window);
        }
    } else if (!strcmp(action, "fullscreen")) toggle_fullscreen();
    else if (!strcmp(action, "close")) gtk_window_close(window);
    else if (!strcmp(action, "drag")) {
        if (move_button_down && !is_fullscreen()) {
            move_button_down = FALSE;
            gtk_window_begin_move_drag(window, GDK_BUTTON_PRIMARY, (int)move_x, (int)move_y, move_time);
        }
    } else if (strcmp(action, "state")) return -1;
    return (gtk_window_is_maximized(window) ? 1 : 0) | (is_fullscreen() ? 2 : 0);
}

static void window_destroyed(GtkWidget *widget, gpointer unused)
{
    (void)widget; (void)unused;
    g_atomic_int_set(&running, FALSE);
    if (fence_timer) g_source_remove(fence_timer);
    fence_timer = waiting_fence = 0;
    window = NULL;
    view = NULL;
    inkrail_close_timer(0, NULL);
    gtk_main_quit();
}

void inkrail_error(const char *text)
{
    g_printerr("Inkrail: %s\n", text);
    if (!window || smoke_dir) return;
    GtkWidget *dialog = gtk_message_dialog_new(window, GTK_DIALOG_MODAL | GTK_DIALOG_DESTROY_WITH_PARENT,
                                              GTK_MESSAGE_ERROR, GTK_BUTTONS_CLOSE, "%s", text);
    gtk_dialog_run(GTK_DIALOG(dialog));
    gtk_widget_destroy(dialog);
}

void inkrail_startup_error(const char *text)
{
    if (!gtk_init_check(NULL, NULL)) return;
    GtkWidget *dialog = gtk_message_dialog_new(NULL, GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR, GTK_BUTTONS_CLOSE, "%s", text);
    gtk_window_set_title(GTK_WINDOW(dialog), "Inkrail");
    gtk_dialog_run(GTK_DIALOG(dialog));
    gtk_widget_destroy(dialog);
}

int inkrail_discard(void)
{
    if (!window || smoke_dir) return 0;
    GtkWidget *dialog = gtk_message_dialog_new(window, GTK_DIALOG_MODAL | GTK_DIALOG_DESTROY_WITH_PARENT,
        GTK_MESSAGE_WARNING, GTK_BUTTONS_NONE, "%s", "Inkrail could not confirm that your writing was saved.");
    gtk_message_dialog_format_secondary_text(GTK_MESSAGE_DIALOG(dialog), "%s", "Close anyway and lose unsaved changes?");
    gtk_dialog_add_buttons(GTK_DIALOG(dialog), "_Keep writing", GTK_RESPONSE_CANCEL, "_Close anyway", GTK_RESPONSE_ACCEPT, NULL);
    gtk_dialog_set_default_response(GTK_DIALOG(dialog), GTK_RESPONSE_CANCEL);
    gboolean discard = gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT;
    gtk_widget_destroy(dialog);
    return discard;
}

static void load_changed(WebKitWebView *browser, WebKitLoadEvent event, gpointer unused)
{
    (void)browser; (void)unused;
    if (event == WEBKIT_LOAD_COMMITTED) loading = FALSE;
}

static gboolean load_failed(WebKitWebView *browser, WebKitLoadEvent event, const char *uri,
                            GError *error, gpointer unused)
{
    (void)browser; (void)event; (void)unused;
    if (!is_desk(uri) || g_error_matches(error, WEBKIT_NETWORK_ERROR, WEBKIT_NETWORK_ERROR_CANCELLED) ||
        g_error_matches(error, WEBKIT_POLICY_ERROR, WEBKIT_POLICY_ERROR_FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE))
        return TRUE;
    exit_status = 1;
    inkrail_error("The writing desk could not load. Check that the complete Inkrail bundle is installed.");
    inkrail_quit();
    return TRUE;
}

static void renderer_stopped(WebKitWebView *browser, WebKitWebProcessTerminationReason reason, gpointer unused)
{
    (void)browser; (void)reason; (void)unused;
    if (window && !exit_status) {
        exit_status = 1;
        inkrail_error("The writing window stopped. Reopen Inkrail to return to your last saved letter.");
        inkrail_quit();
    }
}

int inkrail_run(const char *ui_dir, const char *token, const char *automation_dir,
                RequestHandler request, Notify close_request)
{
    // NVIDIA's Wayland explicit-sync path can terminate WebKit's renderer.
    // Preserve user overrides and GPU acceleration on the affected driver.
    if (g_getenv("WAYLAND_DISPLAY") && g_file_test("/proc/driver/nvidia/version", G_FILE_TEST_EXISTS))
        g_setenv("__NV_DISABLE_EXPLICIT_SYNC", "1", FALSE);
    g_set_prgname("inkrail");
    g_set_application_name("Inkrail");
    if (!gtk_init_check(NULL, NULL)) {
        g_printerr("Inkrail needs a graphical session (Wayland or X11).\n");
        return 1;
    }

    ui_fd = open(ui_dir, O_DIRECTORY | O_RDONLY | O_CLOEXEC);
    if (ui_fd < 0) {
        g_printerr("The Inkrail desk folder could not be opened: %s\n", g_strerror(errno));
        return 1;
    }

    start_uri = g_strdup_printf("%s#%s", desk_page, token);
    smoke_dir = automation_dir && *automation_dir ? automation_dir : NULL;
    smoke_html_exports = 0;
    on_request = request;
    on_close = close_request;
    loading = TRUE;
    has_input = FALSE;
    exit_status = 0;

    WebKitWebContext *context = webkit_web_context_new_ephemeral();
    webkit_web_context_register_uri_scheme(context, "inkrail", serve_asset, NULL, NULL);
    WebKitSecurityManager *security = webkit_web_context_get_security_manager(context);
    webkit_security_manager_register_uri_scheme_as_secure(security, "inkrail");
    webkit_security_manager_register_uri_scheme_as_cors_enabled(security, "inkrail");
    g_signal_connect(context, "download-started", G_CALLBACK(cancel_download), NULL);

    window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
    gtk_window_set_title(window, "Inkrail");
    // The desk header draws the controls. Retain GTK's client-side resize edges.
    GtkWidget *titlebar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
    gtk_widget_set_no_show_all(titlebar, TRUE);
    gtk_window_set_titlebar(window, titlebar);
    gtk_window_set_default_size(window, 1080, 760);
    gtk_widget_set_size_request(GTK_WIDGET(window), 640, 480);
    g_autofree char *icon = g_build_filename(ui_dir, "assets", "AppIcon.png", NULL);
    gtk_window_set_icon_from_file(window, icon, NULL);
    view = WEBKIT_WEB_VIEW(webkit_web_view_new_with_context(context));
    g_object_unref(context);
    GdkRGBA background;
    gdk_rgba_parse(&background, "#1b1d1b");
    webkit_web_view_set_background_color(view, &background);
    WebKitSettings *settings = webkit_web_view_get_settings(view);
    webkit_settings_set_print_backgrounds(settings, TRUE);
    webkit_settings_set_enable_developer_extras(settings, FALSE);
    webkit_settings_set_javascript_can_open_windows_automatically(settings, FALSE);
    webkit_settings_set_enable_back_forward_navigation_gestures(settings, FALSE);
    if (smoke_dir) webkit_settings_set_enable_write_console_messages_to_stdout(settings, TRUE);
    WebKitUserContentManager *manager = webkit_web_view_get_user_content_manager(view);
    g_signal_connect(manager, "script-message-received::inkrail", G_CALLBACK(receive), NULL);
    webkit_user_content_manager_register_script_message_handler(manager, "inkrail");
    g_signal_connect(manager, "script-message-received::inkrailClose", G_CALLBACK(finish_fence), NULL);
    webkit_user_content_manager_register_script_message_handler(manager, "inkrailClose");
    WebKitUserScript *fence = webkit_user_script_new(fence_script, WEBKIT_USER_CONTENT_INJECT_TOP_FRAME,
        WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, NULL, NULL);
    webkit_user_content_manager_add_script(manager, fence);
    webkit_user_script_unref(fence);
    g_signal_connect(view, "decide-policy", G_CALLBACK(navigation), NULL);
    g_signal_connect(view, "permission-request", G_CALLBACK(deny_permission), NULL);
    g_signal_connect(view, "context-menu", G_CALLBACK(edit_menu), NULL);
    g_signal_connect(view, "web-process-terminated", G_CALLBACK(renderer_stopped), NULL);
    g_signal_connect(view, "load-changed", G_CALLBACK(load_changed), NULL);
    g_signal_connect(view, "load-failed", G_CALLBACK(load_failed), NULL);
    g_signal_connect(view, "event", G_CALLBACK(record_input), NULL);
    gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
    g_signal_connect(window, "delete-event", G_CALLBACK(delete_window), NULL);
    g_signal_connect(window, "destroy", G_CALLBACK(window_destroyed), NULL);
    g_signal_connect(window, "key-press-event", G_CALLBACK(fullscreen_key), NULL);
    g_signal_connect(window, "window-state-event", G_CALLBACK(window_state_changed), NULL);
    g_atomic_int_set(&running, TRUE);
    guint terminate = g_unix_signal_add(SIGTERM, terminate_session, NULL);
    guint interrupt = g_unix_signal_add(SIGINT, terminate_session, NULL);
    gtk_widget_show_all(GTK_WIDGET(window));
    webkit_web_view_load_uri(view, start_uri);
    gtk_main();

    g_source_remove(interrupt);
    g_source_remove(terminate);
    g_clear_pointer(&start_uri, g_free);
    close(ui_fd);
    ui_fd = -1;
    smoke_dir = NULL;
    return exit_status;
}

// Keep in sync with Chooser in GtkHost.cs.
enum {
    CHOOSE_IMPORT, CHOOSE_TEXT, CHOOSE_MARKDOWN, CHOOSE_INTERACTIVE,
    CHOOSE_PDF, CHOOSE_FOLDER, CHOOSE_RTF, CHOOSE_TEXT_PDF, CHOOSE_READER, CHOOSE_QR_CARD
};

static const char *const formats[][5] = {
    [CHOOSE_TEXT] = {"txt"}, [CHOOSE_MARKDOWN] = {"md", "markdown", "mdown", "mkd"},
    [CHOOSE_INTERACTIVE] = {"html", "htm"}, [CHOOSE_PDF] = {"pdf"},
    [CHOOSE_RTF] = {"rtf"}, [CHOOSE_TEXT_PDF] = {"pdf"}, [CHOOSE_READER] = {"inkrail"},
    [CHOOSE_QR_CARD] = {"png"}
};

static void add_patterns(GtkFileFilter *filter, int kind)
{
    for (size_t i = 0; formats[kind][i]; i++) {
        g_autofree char *pattern = g_strconcat("*.", formats[kind][i], NULL);
        g_autofree char *upper = g_ascii_strup(pattern, -1);
        gtk_file_filter_add_pattern(filter, pattern);
        gtk_file_filter_add_pattern(filter, upper);
    }
}

static char *normalize_export_name(char *path, int kind)
{
    const char *suffix = strrchr(path, '.');
    if (suffix) {
        for (size_t i = 0; formats[kind][i]; i++)
            if (!g_ascii_strcasecmp(suffix + 1, formats[kind][i])) return path;
    }
    char *final = g_strconcat(path, ".", formats[kind][0], NULL);
    g_free(path);
    struct stat existing;
    if (g_lstat(final, &existing) == 0) {
        // The native chooser confirmed the name typed by the writer. Appending
        // a suffix selects a different file, which needs its own confirmation.
        g_autofree char *name = g_filename_display_basename(final);
        GtkWidget *dialog = gtk_message_dialog_new(window, GTK_DIALOG_MODAL | GTK_DIALOG_DESTROY_WITH_PARENT,
            GTK_MESSAGE_QUESTION, GTK_BUTTONS_NONE, "Replace “%s”?", name);
        gtk_message_dialog_format_secondary_text(GTK_MESSAGE_DIALOG(dialog), "%s", "The file already exists. Replacing it will overwrite its contents.");
        gtk_dialog_add_buttons(GTK_DIALOG(dialog), "_Cancel", GTK_RESPONSE_CANCEL, "_Replace", GTK_RESPONSE_ACCEPT, NULL);
        gtk_dialog_set_default_response(GTK_DIALOG(dialog), GTK_RESPONSE_CANCEL);
        gboolean accepted = gtk_dialog_run(GTK_DIALOG(dialog)) == GTK_RESPONSE_ACCEPT;
        gtk_widget_destroy(dialog);
        if (!accepted) g_clear_pointer(&final, g_free);
    } else if (errno != ENOENT) {
        inkrail_error(g_strerror(errno));
        g_clear_pointer(&final, g_free);
    }
    return final;
}

char *inkrail_choose(int kind, const char *suggested)
{
    static const char *const titles[] = {"Import a letter", "Export text", "Export Markdown",
        "Export interactive letter", "Export letter as PDF", "Choose your Inkrail library folder",
        "Export rich text (RTF)", "Export text-only PDF", "Save Inkrail reader file", "Save Inkrail QR card"};
    static const char *const filter_names[] = {"Text and Markdown", "Text", "Markdown", "HTML", "PDF",
        NULL, "Rich Text Format", "PDF", "Inkrail reader file", "Inkrail QR card"};
    if (kind < 0 || kind >= (int)G_N_ELEMENTS(titles) || !window) return NULL;
    if (smoke_dir) {
        static const char *const names[] = {"import.md", "export.txt", "export.md", "export.html", "export.pdf",
            "library", "export.rtf", "export-text.pdf", "export.inkrail", "export.png"};
        if (kind == CHOOSE_INTERACTIVE && smoke_html_exports++ > 0)
            return g_build_filename(smoke_dir, "export-protected.html", NULL);
        return g_build_filename(smoke_dir, names[kind], NULL);
    }
    gboolean saving = kind != CHOOSE_IMPORT && kind != CHOOSE_FOLDER;
    GtkFileChooserAction action = saving ? GTK_FILE_CHOOSER_ACTION_SAVE :
        kind == CHOOSE_FOLDER ? GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER : GTK_FILE_CHOOSER_ACTION_OPEN;
    g_autoptr(GtkFileChooserNative) dialog = gtk_file_chooser_native_new(titles[kind], window, action,
        saving ? "_Save" : kind == CHOOSE_FOLDER ? "_Choose" : "_Open", "_Cancel");
    GtkFileChooser *chooser = GTK_FILE_CHOOSER(dialog);
    gtk_native_dialog_set_modal(GTK_NATIVE_DIALOG(dialog), TRUE);
    gtk_file_chooser_set_local_only(chooser, TRUE);
    if (kind != CHOOSE_FOLDER) {
        GtkFileFilter *filter = gtk_file_filter_new();
        gtk_file_filter_set_name(filter, filter_names[kind]);
        if (kind == CHOOSE_IMPORT) {
            gtk_file_filter_add_mime_type(filter, "text/plain");
            gtk_file_filter_add_mime_type(filter, "text/markdown");
            add_patterns(filter, CHOOSE_TEXT);
            add_patterns(filter, CHOOSE_MARKDOWN);
        } else {
            add_patterns(filter, kind);
        }
        gtk_file_chooser_add_filter(chooser, filter);
        if (kind == CHOOSE_IMPORT) {
            filter = gtk_file_filter_new();
            gtk_file_filter_set_name(filter, "All files");
            gtk_file_filter_add_pattern(filter, "*");
            gtk_file_chooser_add_filter(chooser, filter);
        }
    }
    if (saving) {
        gtk_file_chooser_set_do_overwrite_confirmation(chooser, TRUE);
        if (suggested && *suggested) gtk_file_chooser_set_current_name(chooser, suggested);
    }
    if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(dialog)) != GTK_RESPONSE_ACCEPT) return NULL;
    char *path = gtk_file_chooser_get_filename(chooser);
    if (path && !g_utf8_validate(path, -1, NULL)) {
        inkrail_error("Choose a filename that can be represented in UTF-8.");
        g_clear_pointer(&path, g_free);
    }
    return saving && path ? normalize_export_name(path, kind) : path;
}

void inkrail_free(void *data)
{
    g_free(data);
}

void inkrail_copy_reader_link(const char *link)
{
    GtkClipboard *clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
    gtk_clipboard_set_text(clipboard, link, -1);
    gtk_clipboard_store(clipboard);
}

int inkrail_open_uri(const char *uri)
{
    return window && gtk_show_uri_on_window(window, uri, GDK_CURRENT_TIME, NULL);
}

int inkrail_reveal(const char *path)
{
    g_autofree char *uri = g_filename_to_uri(path, NULL, NULL);
    return uri && inkrail_open_uri(uri);
}

typedef struct {
    PrintResult done;
    gboolean failed;
} PrintJob;

static void print_failed(WebKitPrintOperation *operation, GError *error, PrintJob *job)
{
    (void)operation;
    job->failed = TRUE;
    g_printerr("Inkrail PDF: %s\n", error->message);
}

static void print_finished(WebKitPrintOperation *operation, PrintJob *job)
{
    job->done(!job->failed);
    g_free(job);
    g_object_unref(operation);
}

void inkrail_print(const char *path, double width_px, double height_px, PrintResult done)
{
    g_autofree char *uri = g_filename_to_uri(path, NULL, NULL);
    if (!view || !uri || !isfinite(width_px) || !isfinite(height_px) || width_px <= 0 || height_px <= 0) {
        done(0);
        return;
    }
    // WebKit measures CSS pixels at 96 dpi. Give GTK the sheet size in inches.
    g_autoptr(GtkPrintSettings) settings = gtk_print_settings_new();
    g_autoptr(GtkPageSetup) setup = gtk_page_setup_new();
    GtkPaperSize *paper = gtk_paper_size_new_custom("inkrail-sheet", "Inkrail sheet",
        width_px / 96.0, height_px / 96.0, GTK_UNIT_INCH);
    gtk_page_setup_set_paper_size(setup, paper);
    gtk_page_setup_set_top_margin(setup, 0, GTK_UNIT_POINTS);
    gtk_page_setup_set_bottom_margin(setup, 0, GTK_UNIT_POINTS);
    gtk_page_setup_set_left_margin(setup, 0, GTK_UNIT_POINTS);
    gtk_page_setup_set_right_margin(setup, 0, GTK_UNIT_POINTS);
    gtk_print_settings_set_paper_size(settings, paper);
    gtk_paper_size_free(paper);
    // GTK registers its virtual printer under the translated display name.
    gtk_print_settings_set_printer(settings, g_dgettext("gtk30", "Print to File"));
    gtk_print_settings_set(settings, GTK_PRINT_SETTINGS_OUTPUT_FILE_FORMAT, "pdf");
    gtk_print_settings_set(settings, GTK_PRINT_SETTINGS_OUTPUT_URI, uri);

    WebKitPrintOperation *operation = webkit_print_operation_new(view);
    webkit_print_operation_set_page_setup(operation, setup);
    webkit_print_operation_set_print_settings(operation, settings);
    PrintJob *job = g_new0(PrintJob, 1);
    job->done = done;
    g_signal_connect(operation, "failed", G_CALLBACK(print_failed), job);
    g_signal_connect(operation, "finished", G_CALLBACK(print_finished), job);
    webkit_print_operation_print(operation);
}
