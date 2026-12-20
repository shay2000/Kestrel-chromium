"""Local pages shared by the Chromium control and macOS desktop replay."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler
import json
import threading
from loopback_fixture import LoopbackServer

DRAFT = "Café 東京 مرحبا 🪶"
STYLE = """<!doctype html><meta charset="utf-8"><title>Field journal</title>
<style>body{font:24px system-ui;margin:6vh 8vw;background:#edf5f7;color:#143544}
input,button{font:inherit;position:fixed;left:10%;width:80%;height:20vh;top:37vh}
article{margin-top:55vh;max-width:40em;line-height:1.6}</style>"""
EDITOR = STYLE + """<h1>Field journal</h1><p id="status">Write a note</p>
<form action="/review"><input aria-label="Journal note" autofocus></form>
<script>
const field = document.querySelector("input");
function report(event) {
    document.querySelector("#status").textContent = event;
    fetch("/event/" + event, {method:"POST",keepalive:true});
}
function check() {
    if (field.value === EXPECTED) report("Draft saved");
    else if (!field.value) report("Empty editor");
}
field.oninput = check;
window.onpageshow = () => setTimeout(check, 0);
</script>""".replace("EXPECTED", json.dumps(DRAFT))
REVIEW = STYLE + """<h1>Review the journal</h1>
<form method="post" action="/submit"><button autofocus>Confirm test entry</button></form>"""
ARTICLE = STYLE + """<h1>Journal received</h1><p>Scroll to read the field notes.</p><article>""" + (
    "<p>The kestrel hovers over the meadow. Its wings hold steady in the wind.</p>" * 32
) + """<h2>End of field notes</h2></article>"""


UPLOAD_NAME = "Café 東京.txt"
UPLOAD_BYTES = b"Kestrel synthetic attachment"
PAIR = {"Résumé 東京.txt": b"First test file", "مرحبا 🪶.txt": b"Second test file"}
UPLOADS = {"/upload": UPLOAD_BYTES, **{f"/pair/{i}": data for i, data in enumerate(PAIR.values())}}


def attachment_page(multiple):
    files = PAIR if multiple else {UPLOAD_NAME: UPLOAD_BYTES}
    expected = [[name, data.decode(), f"/pair/{i}" if multiple else "/upload"]
                for i, (name, data) in enumerate(files.items())]
    return STYLE + """<h1>Attachment check</h1>
<input type="file" multiple><script>
const picker = document.querySelector("input");
const heading = document.querySelector("h1");
const expected = EXPECTED_FILES;
picker.oncancel = () => fetch("/cancelled", {method:"POST"});
picker.onchange = async () => {
    const files = Array.from(picker.files);
    if (files.length !== expected.length) return heading.textContent = "Unexpected count";
    const selected = [];
    for (const [name, text, path] of expected) {
        const file = files.find(item => item.name.normalize("NFC") === name);
        if (!file || file.size !== text.length || await file.text() !== text)
            return heading.textContent = "Unexpected selection";
        selected.push([file, path]);
    }
    for (const [file, path] of selected) {
        const response = await fetch(path, {method:"POST", body:file});
        if (!response.ok) return heading.textContent = "Upload rejected";
    }
    heading.textContent = selected.length === 1 ? "Attachment received" : "Both attachments received";
};
</script>""".replace("EXPECTED_FILES", json.dumps(expected))


class Journal(BaseHTTPRequestHandler):
    def send_page(self, page):
        data = page.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        route = self.path.split("?")[0]
        self.server.visits.append(route)
        if route in ("/start", "/via"):
            self.send_response(302)
            self.send_header("Location", "/via" if route == "/start" else "/editor")
            self.end_headers()
        elif route in ("/attachment", "/attachments"):
            self.send_page(attachment_page(route == "/attachments"))
        elif route == "/editor":
            self.send_page(EDITOR)
        elif route == "/review":
            self.send_page(REVIEW)
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path in UPLOADS:
            data = UPLOADS[self.path]
            if (self.headers.get("Content-Length") != str(len(data))
                    or self.rfile.read(len(data)) != data):
                self.server.visits.append("unexpected upload")
                self.send_error(400)
                return
            self.server.visits.append(self.path[1:])
            self.send_response(204)
            self.end_headers()
        elif self.path == "/cancelled":
            self.server.visits.append("cancelled")
            self.send_response(204)
            self.end_headers()
        elif self.path == "/submit":
            self.server.visits.append("POST")
            self.send_page(ARTICLE)
        elif self.path in ("/event/Draft%20saved", "/event/Empty%20editor"):
            self.server.visits.append(self.path)
            self.send_response(204)
            self.end_headers()
        else:
            self.send_error(404)

    def log_message(self, *_):
        pass


@contextmanager
def journal():
    with LoopbackServer(("127.0.0.1", 0), Journal) as server:
        server.visits = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            yield f"http://127.0.0.1:{server.server_port}", server.visits
        finally:
            server.shutdown()
