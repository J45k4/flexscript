"""Offline checks of the fixed public RSA operation using Python integers."""

import os
from pathlib import Path
import random
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "libs/fido/tests/rs256.flex"
RADIX = 1 << 2048


def cases():
    # The odd full-width integers below exercise the arithmetic domain.
    # The native test program separately checks two real signed messages.
    rng = random.Random(0x5253323536)
    for n in (0, 1, (RADIX >> 1) - 1, RADIX >> 1, RADIX - 2):
        yield n, 1
    for n in ((RADIX >> 1) + 1, (RADIX >> 1) + (1 << 32) - 1,
              RADIX - (1 << 32) + 1, RADIX - 1):
        for s in (0, 1, 2, (1 << 32) - 1, 1 << 32, (1 << 1024) + 1,
                  n - 2, n - 1, n, RADIX - 1):
            yield n, s
    for _ in range(64):
        n = rng.getrandbits(2048) | (RADIX >> 1) | 1
        yield n, rng.randrange(n)
        yield n, n - 1
        yield n, n
        yield n, rng.randrange(n, RADIX)


def wire(x):
    return x.to_bytes(256, "big")


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get(
        "FLEXSCRIPT", ROOT / "build/stage2")
    work = ROOT / "build/fido-rsa"
    work.mkdir(parents=True, exist_ok=True)
    corpus = []
    for n, s in cases():
        valid = n.bit_length() == 2048 and n & 1 and s < n
        expected = wire(pow(s, 65537, n)) if valid else b""
        corpus.append((wire(n) + wire(s), expected))
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        binary = Path(tmp) / "rs256"
        for pipeline in ("direct", "ir"):
            subprocess.run([compiler, "--native-pipeline", pipeline, SOURCE, "-o", binary],
                           check=True, env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")})
            subprocess.run([binary], check=True, env={"PATH": ""}, timeout=15)
            for i, (data, expected) in enumerate(corpus):
                result = subprocess.run([binary, "--recover"], check=True, input=data,
                                        env={"PATH": ""}, stdout=subprocess.PIPE, timeout=5)
                if result.stdout != expected:
                    raise AssertionError(f"{pipeline} public RSA case {i} differs")
            print(f"Passed RS256 signatures and {len(corpus)} public RSA cases ({pipeline})")


if __name__ == "__main__":
    main()
