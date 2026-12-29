/* pptxed: shows PowerPoint files (.pptx) with their animations, buttons and
 * sounds. Needs no internet. Link with the pptxed library (see README.md).
 * For C, and for every language that can call C. Paths are UTF-8. */
#ifndef PPTXED_H
#define PPTXED_H

#ifdef __cplusplus
extern "C" {
#endif

/* Shows the PowerPoint in a window and returns when it is closed or the show
 * is over: 0, or 1 when it could not be shown. Call it from the main thread. */
int pptxed_show(const char *path);

/* The show as one web page, for a web view of your own; NULL when the file
 * cannot be read. Give it back with pptxed_free. */
char *pptxed_html(const char *path);
void pptxed_free(char *html);

#ifdef __cplusplus
}
#endif
#endif
