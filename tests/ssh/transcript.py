"""Independent RFC 4253 / 8731 transcript and key schedule byte comparisons."""
from hashlib import sha256
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def field(value):
    return len(value).to_bytes(4, "big") + value


def reference(server, rekey, zeros, high):
    local = b"SSH-2.0-Flexscript_1.0"
    client = b"SSH-2.0-Client" if server else local
    peer = local if server else b"SSH-2.0-Server"
    host = field(b"ssh-ed25519") + field(bytes(range(32)))
    transcript = b"".join(map(field, [
        client, peer, bytes(range(20, 57)), bytes(range(21, 59)), host,
        bytes(range(64, 96)), bytes(range(96, 128))
    ]))
    secret = bytes(zeros) + bytes(i + 1 + high * 128 for i in range(zeros, 32))
    value = int.from_bytes(secret, "big")
    positive = field(value.to_bytes((value.bit_length() + 8) // 8, "big", signed=True))
    exchange = sha256(transcript + positive).digest()
    sid = bytes(range(224, 256)) if rekey else exchange
    keys = [sha256(positive + exchange + bytes([letter]) + sid).digest() for letter in b"ABCD"]
    return exchange + sid + b"".join(keys)


def main():
    root = Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory() as name:
        for pipeline in ("ir", "direct"):
            exe = Path(name) / pipeline
            subprocess.run([sys.argv[1], "--native-pipeline", pipeline, root / "libs/ssh/tests/kex.flex",
                            "-o", exe], env={**os.environ, "FLEXSCRIPT_LIB": str(root / "libs")}, check=True)
            data = subprocess.check_output([exe, "emit"], env={"PATH": ""}, timeout=10)
            if len(data) != 256 * 192:
                raise AssertionError("truncated transcript stream")
            for i in range(256):
                record = data[192*i:192*(i+1)]
                if record != reference(i >> 7, (i >> 6) & 1, (i >> 1) & 31, i & 1):
                    raise AssertionError(f"SSH key exchange mismatch at vector {i}")
            print(f"Passed 256 SSH transcript and key schedule comparisons ({pipeline})")


if __name__ == "__main__":
    main()
