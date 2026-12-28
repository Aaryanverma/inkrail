#ifndef INKRAIL_CORE_H
#define INKRAIL_CORE_H

#ifdef __cplusplus
extern "C" {
#endif

/* Strings are NUL-terminated UTF-8. Each instance has a single serial owner.
 * Copy the borrowed token before handing the core off to a worker thread. */
typedef struct InkrailCore InkrailCore;
InkrailCore *inkrail_core_new(const char *absolute_profile);
const char *inkrail_core_token(const InkrailCore *core);
void inkrail_core_free(InkrailCore *core);
void inkrail_string_free(char *text);

enum InkrailAction {
    INKRAIL_NONE, INKRAIL_READY, INKRAIL_CLOSED, INKRAIL_CLOSE_FAILED,
    INKRAIL_PDF_BEGIN, INKRAIL_PRINT, INKRAIL_PDF_END, INKRAIL_PDF_ABORT
};
/* Only authenticated requests may display dialogs. The return value is a
 * chooser kind (0/1/2/3/4/6/7), 10 for window controls, 11 for reveal,
 * 12 for a PDF reservation, or -1 for no native UI action.
 * Release the optional suggested filename or window action with inkrail_string_free. */
int inkrail_core_dialog(const char *token, const char *json, char **suggestion);
/* selection comes from the native chooser, never from web content. Pass NULL
 * for cancellation or no chooser. For window actions pass decimal state flags
 * (-1 on error), for reveal pass "1" on success, and for beginPdfExport
 * pass "1" only if a close or print isn't already pending. Evaluate the returned
 * script only in the trusted desk, then release it with inkrail_string_free.
 * Invalid or unauthenticated messages return NULL. */
char *inkrail_core_dispatch(InkrailCore *core, const char *json, int *action, const char *selection);
/* INKRAIL_PRINT returns NULL instead of a reply. Print to the temporary path
 * (release with inkrail_string_free) using CSS pixel dimensions. Call finish
 * once even on failure, then evaluate and release its reply as above. */
int inkrail_core_print_job(InkrailCore *core, char **tmp_path, double *width, double *height);
char *inkrail_core_finish_print(InkrailCore *core, int success);

#ifdef __cplusplus
}
#endif
#endif
