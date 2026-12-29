"""Makes pptxed.html, the whole player in one file: python3 build.py

Needs Flutter. Run it after every change to pptxed, before a new version.
"""

import base64
import gzip
import json
import shutil
import subprocess
from pathlib import Path

HERE = Path(__file__).parent
PLAYER = HERE / "player"
BUILT = PLAYER / "build" / "web"


def once(text: str, old: str, new: str) -> str:
    """Stops when a new Flutter version changed what is replaced here."""
    if text.count(old) != 1:
        raise SystemExit(f"{old!r} is in the engine {text.count(old)} times, not once")
    return text.replace(old, new)


subprocess.run(
    [shutil.which("flutter"), "build", "web", "--release", "--no-web-resources-cdn",
     "--no-tree-shake-icons", "--no-source-maps"],
    cwd=PLAYER, check=True,
)

# A script of a page, not a module: a page in one file has nothing to import from.
engine = (BUILT / "canvaskit" / "canvaskit.js").read_text()
engine = once(engine, "export default CanvasKitInit;", "")
engine = engine.replace("import.meta.url", "document.baseURI")

files = {
    "canvaskit.js": engine.encode(),
    "canvaskit.wasm": (BUILT / "canvaskit" / "canvaskit.wasm").read_bytes(),
    "main.dart.js": (BUILT / "main.dart.js").read_bytes(),
}
for file in sorted((BUILT / "assets").rglob("*")):
    if file.is_file():
        files[file.relative_to(BUILT).as_posix()] = file.read_bytes()

packed = {
    name: base64.b64encode(gzip.compress(data, 9, mtime=0)).decode()
    for name, data in files.items()
}
page = (PLAYER / "web" / "page.html").read_text()
(HERE / "pptxed.html").write_text(once(page, "/*FILES*/", json.dumps(packed)))
for name, data in files.items():
    print(f"{len(data) / 1e6:6.2f} MB, packed {len(packed[name]) / 1e6:5.2f}  {name}")
print(f"{(HERE / 'pptxed.html').stat().st_size / 1e6:6.2f} MB  pptxed.html")
