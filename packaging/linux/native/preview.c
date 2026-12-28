// Opt-in GTK launcher for the Rust host. Production uses the same GTK shell.
#define _GNU_SOURCE
#include "../../native/inkrail_core.h"
#include <errno.h>
#include <fcntl.h>
#include <glib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

// inkrail-gtk.c owns WebKit, modal dialogs and the keyboard queue on close.
int inkrail_run(const char *, const char *, const char *, void (*)(const char *), void (*)(void));
void inkrail_eval(const char *);
void inkrail_quit(void);
void inkrail_close_timer(int, void (*)(void));
void inkrail_sensitive(int);
int inkrail_discard(void);
int inkrail_window_action(const char *);
char *inkrail_choose(int, const char *);
int inkrail_reveal(const char *);
void inkrail_print(const char *, double, double, void (*)(int));
void inkrail_startup_error(const char *);

typedef struct {
    char *packet;
    char *selection;
    int print_success;
} Work;

typedef struct {
    char *path;
    double width, height;
} Print;

typedef struct {
    char *script;
    int action;
} Reply;

static GAsyncQueue *requests;
static Work stop;
static char *token;
static char *library;
static char *smoke_script;
static gboolean started, closing, prompting, saved;
static gboolean pdf_active, close_after_pdf;

static void close_failed(void)
{
    if (!closing) return;
    closing = FALSE;
    inkrail_close_timer(0, NULL);
    inkrail_sensitive(1);
    prompting = TRUE;
    if (smoke_script || inkrail_discard()) inkrail_quit();
    prompting = FALSE;
}

static void request_close(void)
{
    if (closing || prompting) return;
    if (!started) {
        inkrail_quit();
        return;
    }
    if (pdf_active) {
        close_after_pdf = TRUE;
        return;
    }
    closing = TRUE;
    inkrail_sensitive(0);
    inkrail_close_timer(12000, close_failed);
    inkrail_eval("window.dispatchEvent(new Event('inkrail-close-request'))");
}

static gboolean deliver(gpointer data)
{
    Reply *reply = data;
    // inkrail_eval queues the script for the next turn. Commit the window
    // state in this turn before JS can request the next export or close.
    inkrail_eval(reply->script);
    inkrail_string_free(reply->script);
    switch (reply->action) {
    case INKRAIL_READY:
        if (smoke_script) inkrail_eval(smoke_script);
        break;
    case INKRAIL_CLOSED:
        if (closing) {
            inkrail_close_timer(0, NULL);
            saved = TRUE;
            inkrail_quit();
        }
        break;
    case INKRAIL_CLOSE_FAILED:
        close_failed();
        break;
    case INKRAIL_PDF_END:
    case INKRAIL_PDF_ABORT:
        pdf_active = FALSE;
        if (close_after_pdf && reply->action == INKRAIL_PDF_END) request_close();
        close_after_pdf = FALSE;
        break;
    }
    return G_SOURCE_REMOVE;
}

static void print_finished(int success)
{
    Work *work = g_new0(Work, 1);
    work->print_success = success;
    g_async_queue_push(requests, work);
}

static gboolean start_print(gpointer data)
{
    Print *job = data;
    inkrail_print(job->path, job->width, job->height, print_finished);
    inkrail_string_free(job->path);
    return G_SOURCE_REMOVE;
}

// All core access is serialized. Queue replies in order without waiting on
// GTK's main loop, including while a native file chooser is visible.
static gpointer run_worker(gpointer core)
{
    for (;;) {
        Work *work = g_async_queue_pop(requests);
        if (work == &stop) return NULL;
        int action = 0;
        char *script = work->packet
            ? inkrail_core_dispatch(core, work->packet, &action, work->selection)
            : inkrail_core_finish_print(core, work->print_success);
        if (action == INKRAIL_PRINT) {
            Print *job = g_new0(Print, 1);
            if (inkrail_core_print_job(core, &job->path, &job->width, &job->height))
                g_idle_add_full(G_PRIORITY_DEFAULT, start_print, job, g_free);
            else {
                g_free(job);
                script = inkrail_core_finish_print(core, 0);
            }
        }
        if (script) {
            Reply *reply = g_new(Reply, 1);
            *reply = (Reply){script, action};
            g_idle_add_full(G_PRIORITY_DEFAULT, deliver, reply, g_free);
        }
        g_free(work->packet);
        g_free(work->selection);
        g_free(work);
    }
}

static void receive(const char *packet)
{
    started = TRUE;
    Work *work = g_new0(Work, 1);
    work->packet = g_strdup(packet);
    // Only the authenticated dialog request can choose a path. The renderer
    // never supplies a filesystem location to the storage worker.
    char *suggestion = NULL;
    int kind = inkrail_core_dialog(token, packet, &suggestion);
    if (kind == 10) {
        int flags = suggestion ? inkrail_window_action(suggestion) : -1;
        work->selection = g_strdup_printf("%d", flags);
    } else if (kind == 11) {
        if (inkrail_reveal(library)) work->selection = g_strdup("1");
    } else if (kind == 12) {
        // Reserve the export immediately. A close can arrive while autosave
        // is still ahead of beginPdfExport in the disk queue.
        if (!closing && !prompting && !pdf_active) {
            pdf_active = TRUE;
            work->selection = g_strdup("1");
        }
    } else if (kind >= 0) {
        work->selection = inkrail_choose(kind, suggestion);
    }
    if (suggestion) inkrail_string_free(suggestion);
    g_async_queue_push(requests, work);
}

static int startup_error(const char *message)
{
    g_printerr("Inkrail preview: %s\n", message);
    inkrail_startup_error(message);
    return 1;
}

int main(int argc, char **argv)
{
    gboolean smoke = argc == 2 && !strcmp(argv[1], "--smoke");
    if (argc != 1 && !smoke) {
        g_printerr("The native preview only supports its own preview-profile.\n");
        return 1;
    }
    g_autofree char *exe = g_file_read_link("/proc/self/exe", NULL);
    if (!exe) return startup_error("Could not find the preview executable.");
    g_autofree char *base = g_path_get_dirname(exe);
    g_autofree char *ui = g_build_filename(base, "ui", NULL);
    g_autofree char *profile = g_build_filename(base, "preview-profile", NULL);
    if (smoke) {
        g_autofree char *script = g_build_filename(base, "native-smoke.js", NULL);
        if (!g_file_get_contents(script, &smoke_script, NULL, NULL)) {
            g_printerr("The preview smoke test requires its test driver.\n");
            return 1;
        }
    }
    // Never run test scripts against a pre-existing profile, even an empty one.
    if (mkdir(profile, 0700) != 0 && (smoke || errno != EEXIST))
        return startup_error("Could not create a fresh preview profile beside the executable.");
    int lock = open(profile, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB) != 0)
        return startup_error("Could not lock the preview profile. Another preview may already be open.");
    if (smoke) {
        g_autofree char *fixture = g_build_filename(profile, "import.md", NULL);
        if (!g_file_set_contents(fixture, "Imported on Linux.", -1, NULL))
            return startup_error("Could not prepare the preview test letter.");
    }

    InkrailCore *core = inkrail_core_new(profile);
    if (!core) return startup_error("Could not open the isolated preview profile.");
    token = g_strdup(inkrail_core_token(core));
    library = g_build_filename(profile, "Library", NULL);
    requests = g_async_queue_new();
    GThread *worker = g_thread_new("inkrail-library", run_worker, core);
    int result = inkrail_run(ui, token, smoke ? profile : NULL, receive, request_close);
    g_async_queue_push(requests, &stop);
    g_thread_join(worker);
    g_async_queue_unref(requests);
    inkrail_core_free(core);
    g_free(token);
    g_free(library);
    g_free(smoke_script);
    close(lock);
    return smoke && !saved ? 1 : result;
}
