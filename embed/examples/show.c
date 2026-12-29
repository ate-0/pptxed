/* cargo build --release
 * cc examples/show.c -I. -Ltarget/release -lpptxed -Wl,-rpath,target/release -o show
 * ./show lesson.pptx */
#include <stdio.h>

#include "pptxed.h"

int main(int argc, char **argv) {
    if (argc < 2) {
        fputs("which .pptx?\n", stderr);
        return 2;
    }
    return pptxed_show(argv[1]);
}
