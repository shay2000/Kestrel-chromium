"""Deterministic, disposable download responses used by the desktop audit."""
import hashlib
import http.server
import re
import time


LARGE_PATH = "/large.txt"
LARGE_SIZE = 16 * 1024 * 1024
INTERRUPT_AT = 3 * 1024 * 1024


def payload(path):
    # Each block is different, so a duplicated prefix cannot pass the digest check.
    return hashlib.shake_256(path.encode()).digest(LARGE_SIZE if path == LARGE_PATH else 1024 * 1024)


class DownloadFixture(http.server.BaseHTTPRequestHandler):
    names = {"/sample.txt": "shelf", "/duplicate.txt": "shelf", "/parallel.txt": "parallel",
             "/cancel.txt": "cancel", "/retry.txt": "retry", "/changed.txt": "changed",
             LARGE_PATH: "large"}

    def do_GET(self):
        if self.path not in self.names:
            return self.send_error(404)
        interrupted = self.path in ("/retry.txt", "/changed.txt", LARGE_PATH) and not self.server.allow_retry.is_set()
        changed = self.path == "/changed.txt"
        data = payload("/old.txt" if changed and interrupted else self.path)
        requested = self.headers.get("Range", "")
        supports_range = self.path in ("/sample.txt", "/retry.txt", LARGE_PATH)
        start, end = 0, len(data) - 1
        status = 200
        # A stale validator requires a complete new representation.
        if supports_range and requested and self.headers.get("If-Range", '"stable-v1"') == '"stable-v1"':
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", requested)
            if match:
                start = int(match[1])
                end = min(end, int(match[2] or end))
            if not match or start > end:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{len(data)}")
                self.end_headers()
                return
            status = 206
        row = dict(path=self.path, requested=requested, status=status, start=start,
                   end=end, interrupted=interrupted, written=0)
        self.server.requests.append(row)
        self.send_response(status)
        if changed:
            self.send_header("ETag", '"old"' if interrupted else '"new"')
            self.send_header("Accept-Ranges", "none")
        if supports_range:
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("ETag", '"stable-v1"')
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", f'attachment; filename="kestrel-{self.names[self.path]}.txt"')
        if self.path != "/duplicate.txt":
            self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        try:
            # Stop at one absolute offset even when Chromium automatically retries.
            limit = end + 1
            if interrupted:
                limit = min(limit, INTERRUPT_AT if self.path == LARGE_PATH else start + 8192)
            block = 65536 if self.path == LARGE_PATH else 8192
            delay = self.server.delay if self.path in ("/sample.txt", "/cancel.txt") else 0.01
            for offset in range(start, limit, block):
                chunk = data[offset:min(offset + block, limit)]
                self.wfile.write(chunk)
                row["written"] += len(chunk)
                if not interrupted or self.path == LARGE_PATH:
                    time.sleep(delay)
        except OSError:
            pass  # Browser cancelled the response.
