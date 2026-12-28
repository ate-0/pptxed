#!/usr/bin/env bash
# Draws every test deck with LibreOffice, one PNG per slide (96 dpi), for
# tool/fidelity_test.dart to compare the slides with.
#   bash tool/references.sh [out-dir]
# Needs LibreOffice Impress, poppler-utils (pdftoppm) and the look-alike fonts
# the app bundles (Carlito, Caladea, Liberation: made to the widths of Calibri,
# Cambria, Arial/Times New Roman/Courier New). Used in CI only; never shipped
# with the app.
set -euo pipefail
out="${1:-build/slides-reference}"
mkdir -p "$out/pdf"
for deck in test/data/*.pptx; do
  soffice --headless --convert-to pdf --outdir "$out/pdf" "$deck" >/dev/null
done
for pdf in "$out"/pdf/*.pdf; do
  name="$(basename "$pdf" .pdf)"
  pdftoppm -r 96 -png "$pdf" "$out/$name"
done
ls "$out"/*.png | wc -l
