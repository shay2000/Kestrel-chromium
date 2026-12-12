"""Local macOS test fixtures without reverse DNS or network discovery."""
from functools import partial
import http.server
from pathlib import Path
import socketserver


class LoopbackServer(http.server.ThreadingHTTPServer):
    def server_bind(self):
        # HTTPServer.server_bind calls getfqdn, which can trigger a macOS
        # Local Network prompt over the browser on a clean runner.
        socketserver.TCPServer.server_bind(self)
        self.server_name = "localhost"
        self.server_port = self.server_address[1]


if __name__ == "__main__":
    handler = partial(http.server.SimpleHTTPRequestHandler,
                      directory=str(Path(__file__).resolve().parent / "fixtures"))
    with LoopbackServer(("127.0.0.1", 8765), handler) as server:
        server.serve_forever()
