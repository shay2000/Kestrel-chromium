import http.client
from pathlib import Path
import sys
import threading
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from download_fixture import DownloadFixture, payload, LARGE_PATH, LARGE_SIZE, INTERRUPT_AT
from loopback_fixture import LoopbackServer


class DownloadFixtureTests(unittest.TestCase):
    def setUp(self):
        server = self.server = LoopbackServer(("127.0.0.1", 0), DownloadFixture)
        server.allow_retry = threading.Event()
        server.delay = 0
        server.requests = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

    def get(self, path, header=None, validator=None):
        connection = http.client.HTTPConnection(*self.server.server_address, timeout=6)
        self.addCleanup(connection.close)
        headers = {"Range": header} if header else {}
        if validator:
            headers["If-Range"] = validator
        connection.request("GET", path, headers=headers)
        return connection.getresponse()

    def test_large_resume_and_retry_cutoff(self):
        first = self.get(LARGE_PATH)
        with self.assertRaises(http.client.IncompleteRead) as failure:
            first.read()
        prefix = failure.exception.partial
        self.assertEqual(len(prefix), INTERRUPT_AT)
        requested = f"bytes={INTERRUPT_AT}-"
        with self.assertRaises(http.client.IncompleteRead) as stalled:
            self.get(LARGE_PATH, requested).read()
        self.assertEqual(stalled.exception.partial, b"")
        self.server.allow_retry.set()
        tail = self.get(LARGE_PATH, requested, first.getheader("ETag"))
        self.assertEqual(tail.status, 206)
        self.assertEqual(tail.getheader("Content-Range"),
                         f"bytes {INTERRUPT_AT}-{LARGE_SIZE-1}/{LARGE_SIZE}")
        self.assertEqual(prefix + tail.read(), payload(LARGE_PATH))
        self.assertEqual([r["written"] for r in self.server.requests],
                         [INTERRUPT_AT, 0, LARGE_SIZE - INTERRUPT_AT])

    def test_stale_validator_overrides_range(self):
        response = self.get("/sample.txt", "bytes=8192-", '"stale"')
        self.assertEqual(response.status, 200)
        self.assertEqual(response.read(), payload("/sample.txt"))

    def test_interrupted_resume_matches_whole_file(self):
        with self.assertRaises(http.client.IncompleteRead) as failure:
            self.get("/retry.txt").read()
        prefix = failure.exception.partial
        self.assertEqual(len(prefix), 8192)
        self.server.allow_retry.set()
        tail = self.get("/retry.txt", "bytes=8192-")
        self.assertEqual(tail.status, 206)
        self.assertEqual(prefix + tail.read(), payload("/retry.txt"))

    def test_replacement_ignores_old_range_and_has_new_bytes(self):
        initial = self.get("/changed.txt")
        with self.assertRaises(http.client.IncompleteRead) as failure:
            initial.read()
        self.assertEqual(failure.exception.partial, payload("/old.txt")[:8192])
        self.server.allow_retry.set()
        replacement = self.get("/changed.txt", "bytes=8192-")
        self.assertNotEqual(initial.getheader("ETag"), replacement.getheader("ETag"))
        self.assertEqual(replacement.status, 200)
        self.assertEqual(replacement.read(), payload("/changed.txt"))

    def test_duplicate_name_without_length_has_distinct_contents(self):
        first = self.get("/sample.txt")
        duplicate = self.get("/duplicate.txt")
        self.assertEqual(first.getheader("Content-Disposition"), duplicate.getheader("Content-Disposition"))
        self.assertIsNone(duplicate.getheader("Content-Length"))
        self.assertNotEqual(first.read(), duplicate.read())

    def test_full_response_and_invalid_ranges(self):
        response = self.get("/cancel.txt", "bytes=8192-")
        self.assertEqual(response.status, 200)
        self.assertEqual(response.read(), payload("/cancel.txt"))
        self.assertEqual(self.get("/sample.txt", "bytes=21-28").read(), payload("/sample.txt")[21:29])
        self.assertEqual(self.get("/sample.txt", "bytes=1048576-").status, 416)
