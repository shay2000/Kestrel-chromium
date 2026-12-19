from contextlib import closing
import importlib.util
from http.client import IncompleteRead
from pathlib import Path
import threading
import unittest
from urllib.error import HTTPError
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[2]


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


serve = load_module("serve_appcast_fixture", "serve_appcast_fixture.py")
appcast_fixture = load_module("appcast_fixture", "appcast_fixture.py")


class RunningFixture:
    def __init__(self, scenario="valid", host=None):
        if host is None:
            self.server = serve.create_server(port=0, scenario=scenario)
        else:
            self.server = serve.create_server(host=host, port=0, scenario=scenario)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)

    def __enter__(self):
        self.thread.start()
        return self.server

    def __exit__(self, *exc_info):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)


def fetch(url):
    with closing(urlopen(url, timeout=5)) as response:
        return response.status, response.headers, response.read()


class ServeAppcastFixtureTests(unittest.TestCase):
    def test_archive_advertises_exact_bytes_and_only_zip_route(self):
        with RunningFixture() as server:
            old_url = server.payload_url
            archive = b"PK\x03\x04synthetic archive"
            server.set_archive(archive)
            item, = appcast_fixture.validate_appcast(fetch(server.appcast_url)[2].decode())
            self.assertEqual(item["url"], old_url + ".zip")
            self.assertEqual(item["length"], len(archive))
            self.assertEqual(fetch(item["url"])[2], archive)
            with self.assertRaises(HTTPError) as error:
                fetch(old_url)
            self.assertEqual(error.exception.code, 404)

    def test_valid_scenario_serves_loopback_appcast_and_payload(self):
        with RunningFixture("valid") as server:
            self.assertEqual(server.bind_host, "127.0.0.1")
            self.assertGreater(server.port, 0)
            self.assertEqual(server.base_url, f"http://127.0.0.1:{server.port}")
            self.assertEqual(server.appcast_url, server.base_url + "/appcast.xml")
            self.assertEqual(server.payload_url, server.base_url + "/payload")

            status, headers, appcast_body = fetch(server.appcast_url)
            self.assertEqual(status, 200)
            self.assertEqual(int(headers["Content-Length"]), len(appcast_body))
            self.assertIn("application/xml", headers["Content-Type"])
            xml = appcast_body.decode("utf-8")
            self.assertIn(server.payload_url, xml)

            validated = appcast_fixture.validate_appcast(xml)
            self.assertEqual(len(validated), 1)
            self.assertEqual(validated[0]["url"], server.payload_url)
            self.assertEqual(validated[0]["version"], serve.FIXTURE_VERSION)

            payload_status, payload_headers, payload_body = fetch(server.payload_url)
            self.assertEqual(payload_status, 200)
            self.assertEqual(
                int(payload_headers["Content-Length"]), len(payload_body)
            )
            self.assertEqual(payload_body, serve.PAYLOAD_BYTES)
            self.assertEqual(validated[0]["length"], len(payload_body))

    def test_payload_bytes_and_appcast_are_deterministic_across_servers(self):
        with RunningFixture("valid") as first:
            with RunningFixture("valid") as second:
                self.assertNotEqual(first.port, second.port)
                _, _, first_payload = fetch(first.payload_url)
                _, _, first_xml = fetch(first.appcast_url)
                _, _, second_payload = fetch(second.payload_url)
                _, _, second_xml = fetch(second.appcast_url)

                self.assertEqual(first_payload, second_payload)
                self.assertEqual(first_payload, serve.PAYLOAD_BYTES)
                self.assertEqual(
                    first_xml.replace(str(first.port).encode(), b"PORT"),
                    second_xml.replace(str(second.port).encode(), b"PORT"),
                )

    def test_missing_feed_returns_404_for_appcast_but_payload_works(self):
        with RunningFixture("missing-feed") as server:
            with self.assertRaises(HTTPError) as context:
                urlopen(server.appcast_url, timeout=5)
            self.assertEqual(context.exception.code, 404)
            context.exception.close()

            status, headers, payload = fetch(server.payload_url)
            self.assertEqual(status, 200)
            self.assertEqual(int(headers["Content-Length"]), len(payload))
            self.assertEqual(payload, serve.PAYLOAD_BYTES)

    def test_bad_length_declares_a_different_value_from_payload(self):
        with RunningFixture("bad-length") as server:
            _, _, appcast_body = fetch(server.appcast_url)
            _, headers, payload = fetch(server.payload_url)

            self.assertEqual(int(headers["Content-Length"]), len(payload))
            validated = appcast_fixture.validate_appcast(
                appcast_body.decode("utf-8")
            )
            self.assertEqual(len(validated), 1)
            declared = validated[0]["length"]
            self.assertNotEqual(declared, len(payload))
            self.assertEqual(declared, len(serve.PAYLOAD_BYTES) + serve.BAD_LENGTH_OFFSET)
            self.assertEqual(validated[0]["url"], server.payload_url)

    def test_interrupted_transfer_only_succeeds_on_fresh_request(self):
        with RunningFixture("interrupted") as server:
            with self.assertRaises(IncompleteRead) as failure:
                fetch(server.payload_url)
            self.assertEqual(failure.exception.partial, serve.PAYLOAD_BYTES[:len(serve.PAYLOAD_BYTES) // 2])
            self.assertEqual(fetch(server.payload_url)[2], serve.PAYLOAD_BYTES)

    def test_corruption_preserves_length_and_changes_bytes(self):
        with RunningFixture("tampered-payload") as server:
            _, _, actual = fetch(server.payload_url)
            self.assertNotEqual(actual, serve.PAYLOAD_BYTES)
            self.assertEqual(len(actual), len(serve.PAYLOAD_BYTES))

    def test_non_loopback_bind_hosts_are_rejected(self):
        for host in [
            "0.0.0.0",
            "::",
            "::1",
            "192.168.1.20",
            "example.com",
            "localhost.evil.example",
            "",
        ]:
            with self.subTest(host=host):
                with self.assertRaisesRegex(ValueError, "loopback"):
                    serve.create_server(host=host, port=0)

    def test_loopback_hosts_are_accepted(self):
        for host in ("127.0.0.1", "localhost"):
            with self.subTest(host=host):
                with RunningFixture(host=host) as server:
                    self.assertEqual(server.bind_host, host)
                    status, _, body = fetch(server.appcast_url)
                    self.assertEqual(status, 200)
                    self.assertTrue(body.startswith(b"<?xml"))

    def test_unknown_scenario_and_invalid_port_are_rejected(self):
        with self.assertRaisesRegex(ValueError, "scenario"):
            serve.create_server(port=0, scenario="other")
        for port in (-1, 70000, True, "0"):
            with self.subTest(port=port):
                with self.assertRaisesRegex(ValueError, "port"):
                    serve.create_server(port=port)

    def test_cli_parser_defaults_to_loopback_and_ephemeral_port(self):
        args = serve.build_parser().parse_args([])
        self.assertEqual(args.host, "127.0.0.1")
        self.assertEqual(args.port, 0)
        self.assertEqual(args.scenario, "valid")


if __name__ == "__main__":
    unittest.main()
