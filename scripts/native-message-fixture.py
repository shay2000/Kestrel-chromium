#!/usr/bin/env python3
"""Disposable CI companion. Accept exactly one fixed compatibility check."""
import json
import struct
import sys

def main():
    length, = struct.unpack("=I", sys.stdin.buffer.read(4))
    if length > 128 or json.loads(sys.stdin.buffer.read(length)) != {"check": "kestrel-mv3"}:
        return 1
    body = b'{"ok":"kestrel-mv3"}'
    sys.stdout.buffer.write(struct.pack("=I", len(body)) + body)
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
