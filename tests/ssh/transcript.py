"""Independent classic and ML-KEM hybrid SSH transcript and key schedule checks."""
from hashlib import sha256
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def field(value):
    return len(value).to_bytes(4, "big") + value


def reference(server, rekey, zeros, high, hybrid=False):
    local = b"SSH-2.0-Flexscript_1.0"
    client = b"SSH-2.0-Client" if server else local
    peer = local if server else b"SSH-2.0-Server"
    host = field(b"ssh-ed25519") + field(bytes(range(32)))
    qc, qs = bytes(range(64, 96)), bytes(range(96, 128))
    if hybrid:
        host = bytes((5*i + 17) & 255 for i in range(32768 if zeros == 31 else 72 + zeros))
        qc = bytes((7*i + 3) & 255 for i in range(1216))
        qs = bytes((13*i + 1) & 255 for i in range(1120))
    transcript = b"".join(map(field, [
        client, peer, bytes(range(20, 57)), bytes(range(21, 59)), host, qc, qs
    ]))
    secret = bytes(zeros) + bytes(i + 1 + high * 128 for i in range(zeros, 32))
    value = int.from_bytes(secret, "big")
    encoded = field(secret if hybrid else value.to_bytes((value.bit_length() + 8) // 8, "big", signed=True))
    exchange = sha256(transcript + encoded).digest()
    sid = bytes(range(224, 256)) if rekey else exchange
    keys = [sha256(encoded + exchange + bytes([letter]) + sid).digest() for letter in b"ABCD"]
    if hybrid:
        keys += [key + sha256(encoded + exchange + key).digest() for key in keys[2:]]
    return exchange + sid + b"".join(keys)


def main():
    root = Path(__file__).resolve().parents[2]
    with tempfile.TemporaryDirectory() as name:
        for pipeline in ("ir", "direct"):
            exe = Path(name) / pipeline
            subprocess.run([sys.argv[1], "--native-pipeline", pipeline, root / "libs/ssh/tests/kex.flex",
                            "-o", exe], env={**os.environ, "FLEXSCRIPT_LIB": str(root / "libs")}, check=True)
            for hybrid in (False, True):
                args = [exe, "emit"] + (["expanded", "hybrid"] if hybrid else [])
                size = 320 if hybrid else 192
                data = subprocess.check_output(args, env={"PATH": ""}, timeout=15)
                if len(data) != 256 * size:
                    raise AssertionError("truncated transcript stream")
                for i in range(256):
                    record = data[size*i:size*(i+1)]
                    if record != reference(i >> 7, (i >> 6) & 1, (i >> 1) & 31, i & 1, hybrid):
                        raise AssertionError(f"SSH key exchange mismatch at vector {i}, hybrid={hybrid}")
            print(f"Passed 256 classic and 256 hybrid SSH transcript/key schedule comparisons ({pipeline})")


if __name__ == "__main__":
    main()
