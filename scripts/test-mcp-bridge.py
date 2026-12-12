"""Exercise the packaged stdio adapter with a disposable loopback server."""
import http.server
import json
import os
import subprocess
import sys
import threading
from loopback_fixture import LoopbackServer


class Endpoint(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        msg = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert self.path == path
        assert "text/event-stream" in self.headers["Accept"]
        seen.append(msg["method"])
        if msg["method"] == "redirect":
            self.send_response(307)
            self.send_header("Location", "/unexpected")
            self.end_headers()
            return
        self.send_response(200 if "id" in msg else 202)
        self.end_headers()
        if "id" in msg:
            self.wfile.write(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "result": {}}).encode())


path = "/mcp/" + "a" * 64 + "/mcp"
url = "http://127.0.0.1:52768" + path
seen = []
messages = [{"jsonrpc": "2.0", "method": method, **({"id": i} if i != 1 else {})}
            for i, method in enumerate(["initialize", "notifications/initialized", "tools/list", "redirect"])]
with LoopbackServer(("127.0.0.1", 52768), Endpoint) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    result = subprocess.run([sys.argv[1]], env={**os.environ, "KESTREL_MCP_URL": url},
                            input="".join(json.dumps(m) + "\n" for m in messages), text=True,
                            capture_output=True, timeout=15, check=True)
    server.shutdown()
assert seen == [m["method"] for m in messages]
responses = [json.loads(line) for line in result.stdout.splitlines()]
assert [m["id"] for m in responses] == [0, 2, 3]
assert all("result" in m for m in responses[:2]) and "error" in responses[2]
assert path not in result.stdout + result.stderr
print("MCP bridge request, notification and redirect checks passed")
