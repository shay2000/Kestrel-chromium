import http.client
from pathlib import Path
import sys
import threading
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from download_fixture import DownloadFixture, payload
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

    def get(self, path, header=None):
        connection = http.client.HTTPConnection(*self.server.server_address, timeout=6)
        self.addCleanup(connection.close)
        connection.request("GET", path, headers={"Range": header} if header else {})
        return connection.getresponse()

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
