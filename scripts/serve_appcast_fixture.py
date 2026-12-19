#!/usr/bin/env python3
"""Loopback-only HTTP fixture for the offline Sparkle appcast generator.

The fixture never uses signing keys, a production feed or an external network.
It serves a generated appcast and deterministic payload bytes so updater tests
can exercise valid, missing-feed and wrong-length responses on localhost.
"""
import argparse
import http.server
import importlib.util
from pathlib import Path
import socketserver
import threading
from urllib.parse import urlsplit


def _load_appcast_fixture():
    path = Path(__file__).resolve().with_name("appcast_fixture.py")
    spec = importlib.util.spec_from_file_location("appcast_fixture", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


appcast_fixture = _load_appcast_fixture()

DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 0
SCENARIOS = ("valid", "missing-feed", "bad-length", "interrupted", "tampered-payload")
LOOPBACK_BIND_HOSTS = frozenset(appcast_fixture.LOOPBACK_HOSTS)
PAYLOAD_BYTES = b"Kestrel offline appcast fixture payload\n" * 8
BAD_LENGTH_OFFSET = 64
FIXTURE_TITLE = "Kestrel Offline Update Fixture"
FIXTURE_VERSION = "2.0.0"
FIXTURE_SHORT_VERSION = "2.0.0"


def validate_bind_host(host):
    if host is None:
        host = DEFAULT_HOST
    if not isinstance(host, str):
        raise ValueError("bind host must be a loopback host (127.0.0.1 or localhost)")
    normalized = host.strip().lower()
    if normalized not in LOOPBACK_BIND_HOSTS:
        raise ValueError(
            "bind host must be loopback (127.0.0.1 or localhost), "
            f"refusing {host!r}"
        )
    return normalized


def validate_scenario(scenario):
    if scenario not in SCENARIOS:
        choices = ", ".join(SCENARIOS)
        raise ValueError(f"unknown scenario {scenario!r}; expected one of: {choices}")
    return scenario


def validate_port(port):
    if isinstance(port, bool) or not isinstance(port, int) or not 0 <= port <= 65535:
        raise ValueError("port must be an integer between 0 and 65535")
    return port


class AppcastFixtureHandler(http.server.BaseHTTPRequestHandler):
    server_version = "KestrelAppcastFixture/1.0"

    def _send(self, status, body, content_type, include_body=True):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if include_body:
            self.wfile.write(body)

    def _handle(self, include_body=True):
        path = urlsplit(self.path).path
        if path == "/appcast.xml":
            if self.server.scenario == "missing-feed":
                body = b"appcast not found\n"
                self._send(404, body, "text/plain; charset=utf-8", include_body)
                return
            self._send(
                200,
                self.server.appcast_bytes,
                "application/xml; charset=utf-8",
                include_body,
            )
            return
        if path == urlsplit(self.server.payload_url).path:
            payload = self.server.payload_bytes
            if self.server.scenario == "interrupted" and include_body:
                with self.server.transfer_lock:
                    interrupt = not self.server.interrupted
                    self.server.interrupted = True
                if interrupt:
                    self._send(200, payload, "application/octet-stream", include_body=False)
                    self.wfile.write(payload[:len(payload) // 2])
                    self.close_connection = True
                    return
            if self.server.scenario == "tampered-payload":
                payload = bytes([payload[0] ^ 1]) + payload[1:]
            self._send(200, payload, "application/octet-stream", include_body)
            return
        self._send(404, b"not found\n", "text/plain; charset=utf-8", include_body)

    def do_GET(self):
        self._handle(include_body=True)

    def do_HEAD(self):
        self._handle(include_body=False)

    def log_message(self, format, *args):
        return


class AppcastFixtureServer(http.server.ThreadingHTTPServer):
    allow_reuse_address = True

    def __init__(self, host=DEFAULT_HOST, port=DEFAULT_PORT, scenario="valid"):
        self.bind_host = validate_bind_host(host)
        self.scenario = validate_scenario(scenario)
        port = validate_port(port)
        self.transfer_lock = threading.Lock()
        self.interrupted = False
        self.payload_bytes = PAYLOAD_BYTES
        self.appcast_bytes = b""
        super().__init__((self.bind_host, port), AppcastFixtureHandler)
        self.port = self.server_address[1]
        self.base_url = f"http://{self.bind_host}:{self.port}"
        self.appcast_url = f"{self.base_url}/appcast.xml"
        self.payload_url = f"{self.base_url}/payload"
        self.appcast_bytes = self._build_appcast()

    def server_bind(self):
        # Avoid HTTPServer.server_bind's getfqdn lookup, which can trigger a
        # macOS local-network prompt on a clean runner.
        socketserver.TCPServer.server_bind(self)
        self.server_name = self.bind_host
        self.server_port = self.server_address[1]

    def set_archive(self, payload):
        self.payload_bytes = payload
        self.payload_url = self.base_url + "/payload.zip"
        self.appcast_bytes = self._build_appcast()

    def _declared_length(self):
        if self.scenario == "bad-length":
            return len(self.payload_bytes) + BAD_LENGTH_OFFSET
        return len(self.payload_bytes)

    def _build_appcast(self):
        item = appcast_fixture.AppcastItem(
            version=FIXTURE_VERSION,
            short_version=FIXTURE_SHORT_VERSION,
            url=self.payload_url,
            length=self._declared_length(),
        )
        return appcast_fixture.appcast_xml([item], FIXTURE_TITLE).encode("utf-8")


def create_server(host=DEFAULT_HOST, port=DEFAULT_PORT, scenario="valid"):
    return AppcastFixtureServer(host=host, port=port, scenario=scenario)


def build_parser():
    parser = argparse.ArgumentParser(
        description="Serve an offline loopback-only Sparkle appcast fixture."
    )
    parser.add_argument("--host", default=DEFAULT_HOST, help="loopback bind host")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT, help="bind port (0 picks a free port)")
    parser.add_argument("--scenario", choices=SCENARIOS, default="valid")
    return parser


def main(argv=None):
    args = build_parser().parse_args(argv)
    server = create_server(host=args.host, port=args.port, scenario=args.scenario)
    with server:
        print(f"Base URL: {server.base_url}", flush=True)
        print(f"Appcast URL: {server.appcast_url}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
