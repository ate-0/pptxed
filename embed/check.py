"""Opens the example with pptxed.js in a browser without internet: python3 check.py [chrome]"""

import shutil
import subprocess
import sys
import tempfile
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from queue import Empty, Queue
from threading import Thread

PAGE = b"""<!DOCTYPE html><title>check</title><div id="slides" style="height: 90vh"></div>
<script type="module">
  const say = (text) => navigator.sendBeacon('/said', String(text));
  try {
    const { show } = await import('/embed/pptxed.js');
    const file = await fetch('/example/assets/show.pptx');
    const player = await show(document.querySelector('#slides'), await file.blob());
    await player.next();
    say('ok');
  } catch (problem) {
    say(problem);
  }
</script>"""
said = Queue()


class Server(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/":
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(PAGE)

    def do_POST(self):
        said.put(self.rfile.read(int(self.headers["Content-Length"])).decode())
        self.send_response(204)
        self.end_headers()

    def log_message(self, *_):
        pass


names = sys.argv[1:] or ["google-chrome", "chromium", "chromium-browser"]
chrome = next(found for name in names if (found := shutil.which(name)))
server = ThreadingHTTPServer(
    ("127.0.0.1", 0), partial(Server, directory=Path(__file__).resolve().parent.parent)
)
Thread(target=server.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
    browser = subprocess.Popen(
        [chrome, "--headless=new", "--no-sandbox", "--use-angle=swiftshader",
         "--enable-unsafe-swiftshader", f"--user-data-dir={folder}",
         "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1",
         f"http://127.0.0.1:{server.server_port}/"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    try:
        answer = said.get(timeout=60)
    except Empty:
        answer = "nothing after a minute"
    browser.terminate()
    browser.wait()
print(answer)
sys.exit(answer != "ok")
