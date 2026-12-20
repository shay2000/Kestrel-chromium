"""Build a disposable, self-signed MV3 CRX3 and check the ID inside its worker."""
import hashlib
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zipfile


def varint(value):
    if value < 128:
        return bytes([value])
    return bytes([(value & 127) | 128]) + varint(value >> 7)


def field(number, data):
    return varint(number * 8 + 2) + varint(len(data)) + data


def sign_fixture(source):
    with tempfile.TemporaryDirectory() as folder:
        key = str(Path(folder) / "fixture.pem")
        subprocess.run(["openssl", "genrsa", "-out", key, "2048"], check=True)
        public = subprocess.check_output(["openssl", "rsa", "-in", key, "-pubout", "-outform", "DER"])
        identity = hashlib.sha256(public).digest()[:16]
        expected = "".join(chr(97 + int(digit, 16)) for digit in identity.hex())
        for update in (False, True):
            destination = source.with_suffix(".update.crx" if update else ".crx")
            data = io.BytesIO()
            with zipfile.ZipFile(source) as original, zipfile.ZipFile(data, "w") as archive:
                for name in original.namelist():
                    if not name.startswith("Audit/"):
                        continue
                    content = original.read(name)
                    if update and name == "Audit/manifest.json":
                        manifest = json.loads(content)
                        manifest["version"] = "2.0.0"
                        manifest["host_permissions"].append("http://localhost/*")
                        content = json.dumps(manifest).encode()
                    if name == "Audit/worker.js":
                        content = f'if (chrome.runtime.id !== "{expected}") throw Error("Incorrect CRX identity");\n'.encode() + content
                    archive.writestr(name[len("Audit/"):], content)
            signed = field(1, identity)
            message = b"CRX3 SignedData\0" + struct.pack("<I", len(signed)) + signed + data.getvalue()
            signature = subprocess.check_output(["openssl", "dgst", "-sha256", "-sign", key], input=message)
            header = field(2, field(1, public) + field(2, signature)) + field(10000, signed)
            destination.write_bytes(b"Cr24" + struct.pack("<II", 3, len(header)) + header + data.getvalue())
        print(expected)


if __name__ == "__main__":
    sign_fixture(Path(sys.argv[1]))
