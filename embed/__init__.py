"""Shows PowerPoint files (.pptx) with their animations, buttons and sounds. Needs no internet.

    import pptxed
    pptxed.show("lesson.pptx")
"""

import tempfile
from base64 import b64encode
from pathlib import Path

__all__ = ["show", "html"]


def html(path) -> str:
    """The show as one web page, for a web view of your own (Qt, Kivy, a website)."""
    player = Path(__file__).with_name("pptxed.html").read_text(encoding="utf-8")
    file = b64encode(Path(path).read_bytes()).decode()
    return f'{player}<script>pptxed.open("{file}")</script>'


def show(path, fullscreen=False) -> None:
    """Shows the PowerPoint in a window; returns when it is closed or the show is over.

    Call it from the main thread.
    """
    import webview

    class Api:
        def end(self):
            window.destroy()

    page = html(path) + "<script>pptxed.onEnd = () => pywebview.api.end()</script>"
    with tempfile.TemporaryDirectory() as folder:
        file = Path(folder, "show.html")
        file.write_text(page, encoding="utf-8")
        window = webview.create_window(
            Path(path).name, file.as_uri(), js_api=Api(), width=1280, height=720,
            fullscreen=fullscreen, background_color="#000000",
        )
        webview.start()
