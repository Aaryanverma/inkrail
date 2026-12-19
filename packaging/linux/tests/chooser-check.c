// Exercise the actual GTK confirmation when adding a suffix changes the target.
#include "../native/inkrail-gtk.c"

static gboolean answer_dialog(gpointer data)
{
    int response = GPOINTER_TO_INT(data);
    g_autoptr(GList) windows = gtk_window_list_toplevels();
    for (GList *item = windows; item; item = item->next) {
        if (!GTK_IS_MESSAGE_DIALOG(item->data)) continue;
        GtkDialog *dialog = GTK_DIALOG(item->data);
        GtkWidget *default_button = gtk_window_get_default_widget(GTK_WINDOW(dialog));
        g_assert_nonnull(default_button);
        g_assert_cmpint(gtk_dialog_get_response_for_widget(dialog, default_button), ==, GTK_RESPONSE_CANCEL);
        gtk_dialog_response(dialog, response);
        return G_SOURCE_REMOVE;
    }
    g_error("Expected an overwrite confirmation");
    return G_SOURCE_REMOVE;
}

static gboolean timeout_check(gpointer unused)
{
    (void)unused;
    g_error("A file confirmation did not finish");
    return G_SOURCE_REMOVE;
}

int main(int argc, char **argv)
{
    gtk_init(&argc, &argv);
    window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
    g_autofree char *dir = g_dir_make_tmp("inkrail-chooser-XXXXXX", NULL);
    g_assert_nonnull(dir);
    g_autofree char *typed = g_build_filename(dir, "draft", NULL);
    g_autofree char *destination = g_strconcat(typed, ".txt", NULL);
    guint timeout = g_timeout_add_seconds(5, timeout_check, NULL);

    g_autofree char *new_name = normalize_export_name(g_strdup(typed), CHOOSE_TEXT);
    g_assert_cmpstr(new_name, ==, destination);
    g_assert_true(g_file_set_contents(destination, "keep this", -1, NULL));
    g_idle_add(answer_dialog, GINT_TO_POINTER(GTK_RESPONSE_CANCEL));
    g_assert_null(normalize_export_name(g_strdup(typed), CHOOSE_TEXT));
    g_autofree char *original = NULL;
    g_assert_true(g_file_get_contents(destination, &original, NULL, NULL));
    g_assert_cmpstr(original, ==, "keep this");

    g_idle_add(answer_dialog, GINT_TO_POINTER(GTK_RESPONSE_ACCEPT));
    g_autofree char *approved = normalize_export_name(g_strdup(typed), CHOOSE_TEXT);
    g_assert_cmpstr(approved, ==, destination);
    g_autofree char *markdown = g_build_filename(dir, "draft.Markdown", NULL);
    g_autofree char *same = normalize_export_name(g_strdup(markdown), CHOOSE_MARKDOWN);
    g_assert_cmpstr(same, ==, markdown);
    g_autofree char *as_pdf = normalize_export_name(g_strdup(markdown), CHOOSE_PDF);
    g_autofree char *pdf = g_strconcat(markdown, ".pdf", NULL);
    g_assert_cmpstr(as_pdf, ==, pdf);
    g_autofree char *as_text_pdf = normalize_export_name(g_strdup(markdown), CHOOSE_TEXT_PDF);
    g_assert_cmpstr(as_text_pdf, ==, pdf);
    g_autofree char *as_rtf = normalize_export_name(g_strdup(typed), CHOOSE_RTF);
    g_autofree char *rtf = g_strconcat(typed, ".rtf", NULL);
    g_assert_cmpstr(as_rtf, ==, rtf);
    g_autofree char *upper = g_strconcat(typed, ".RTF", NULL);
    g_autofree char *same_rtf = normalize_export_name(g_strdup(upper), CHOOSE_RTF);
    g_assert_cmpstr(same_rtf, ==, upper);

    g_source_remove(timeout);
    g_assert_cmpint(g_unlink(destination), ==, 0);
    g_assert_cmpint(g_rmdir(dir), ==, 0);
    gtk_widget_destroy(GTK_WIDGET(window));
    g_print("GTK export filename and overwrite checks passed.\n");
    return 0;
}
