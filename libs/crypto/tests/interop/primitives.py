"""Compare the public native functions with Python's standard library offline."""
import base64
import hashlib
import hmac
import os
from pathlib import Path
import random
import struct
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent


def hkdf(name, salt, key, info, size):
    prk = hmac.digest(salt, key, name)
    previous = b""
    result = bytearray()
    for i in range(1, 1 + (size + len(prk) - 1) // len(prk)):
        previous = hmac.digest(prk, previous + info + bytes([i]), name)
        result.extend(previous)
    return bytes(result[:size])


def cases():
    # Deterministic fixtures only. Include SHA/SHAKE rates, message padding,
    # HMAC key thresholds, empty fields and partial final output blocks.
    rng = random.Random(0x53484133)
    limits = (1, 32, 48, 56, 64, 72, 104, 112, 128, 136, 144, 168, 256, 512, 1024, 4096, 8192)
    lengths = sorted({n + delta for n in limits for delta in (-1, 0, 1)})
    lengths.extend(rng.randrange(8194) for _ in range(45))
    keys = (0, 1, 31, 32, 63, 64, 65, 127, 128, 129, 257)
    outputs = (0, 1, 31, 32, 33, 63, 64, 65, 127, 128, 129, 168, 255, 257, 513, 1024)
    for i, n in enumerate(lengths):
        msg = rng.randbytes(n)
        key = rng.randbytes(keys[i % len(keys)])
        salt = rng.randbytes(0 if i % 7 == 0 else rng.randrange(130))
        info = rng.randbytes(0 if i % 5 == 0 else rng.randrange(130))
        size = outputs[i % len(outputs)]
        rounds = i % 11 + 1
        header = struct.pack("<6I", n, len(key), len(salt), len(info), size, rounds)
        expected = {}
        for name in ("sha256", "sha512", "sha3_224", "sha3_256", "sha3_384", "sha3_512"):
            expected[name] = hashlib.new(name, msg).digest()
        for name in ("shake_128", "shake_256"):
            expected[name] = hashlib.new(name, msg).digest(size)
        expected["blake2b"] = hashlib.blake2b(msg, digest_size=1 + size % 64).digest()
        for name in ("sha256", "sha512"):
            expected["hmac_" + name] = hmac.digest(key, msg, name)
        for name in ("sha256", "sha512"):
            expected["hkdf_" + name] = hkdf(name, salt, key, info, size)
        for name in ("sha256", "sha512"):
            expected["pbkdf2_" + name] = hashlib.pbkdf2_hmac(name, key, salt, rounds, size or 1)
        expected["hex"] = msg.hex().encode()
        expected["base64"] = base64.b64encode(msg)
        yield header + msg + key + salt + info, expected


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory() as path:
        peer = Path(path) / "primitives"
        for pipeline in ("ir", "direct"):
            subprocess.run([compiler, "--native-pipeline", pipeline, HERE / "primitives.flex",
                            "-o", peer], check=True)
            count = 0
            for i, (request, expected) in enumerate(cases()):
                result = subprocess.run([peer], env={"PATH": ""}, input=request,
                                        stdout=subprocess.PIPE, timeout=15, check=True).stdout
                pos = 0
                for name, value in expected.items():
                    if result[pos:pos + len(value)] != value:
                        raise AssertionError(f"{pipeline} case {i} differs for {name}")
                    pos += len(value)
                    count += 1
                if pos != len(result):
                    raise AssertionError(f"{pipeline} case {i} has unexpected trailing bytes")
            print(f"Passed {count} independent primitive comparisons ({pipeline})")


if __name__ == "__main__":
    main()
