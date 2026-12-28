"""Check public P-384 operations with OpenSSL via cryptography and Python integers."""
import argparse
from hashlib import sha384
from itertools import chain, product
import os
from pathlib import Path
import random
import subprocess
import tempfile
from zipfile import ZipFile

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, utils


ROOT = Path(__file__).resolve().parents[2]
ORDER = int("ffffffffffffffffffffffffffffffffffffffffffffffff"
            "c7634d81f4372ddf581a0db248b0a77aecec196accc52973", 16)
FIELD = 2**384 - 2**128 - 2**96 + 2**32 - 1


def wire(value):
    return value.to_bytes(48, "big")


def reference(pub, digest, sig):
    try:
        key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP384R1(), b"\x04" + pub)
    except ValueError:
        return bytes((0, 0))
    der = utils.encode_dss_signature(int.from_bytes(sig[:48], "big"),
                                     int.from_bytes(sig[48:], "big"))
    try:
        key.verify(der, digest, ec.ECDSA(utils.Prehashed(hashes.SHA384())))
    except InvalidSignature:
        return bytes((1, 0))
    return bytes((1, 1))


def fixtures():
    # AC RAIZ FNMT-RCM SERVIDORES SEGUROS, self-signature over TBSCertificate.
    # SHA-256 fingerprint 554153b13d2cf9ddb753bfbe1a4e0ae08d0aa4187058fe60a2b862b2e4b87bcb.
    pub = bytes.fromhex(
        "f6ba5753c8caabdf364a5221e497d283679ef06551d05e87c747b159f257479b000293441769db42c7b1b23a180eb45d"
        "8cb3665da134f9362c49dbf346fcb34469441366fdd7c5fdaf364dce034d0771cfaf6a05d2a2435a0a526f01034e8e8b")
    digest = bytes.fromhex(
        "425febb3d63eb844e2205fa222dee33fe7dbff53a79bcd418eb74a3b6c089552312eb0e063e8b711c602b23f621a4f78")
    sig = bytes.fromhex(
        "ae4ae32b40c37411f295ad1623de4e0c1ae65da5245e6b447bfc38e24fcb9c4517114c1427265539754a03cc13909f92"
        "fa4a6c608873f3eeb89862a9ce2bc2d98aa670311dafb0944ceb4fc6e3d1f362a73cff932e075c49016769120272bfe7")
    yield "FNMT", pub, digest, sig, True
    for z in (0, 1, ORDER - 1, ORDER, (1 << 384) - 1):
        yield f"digest {z:x}", pub, wire(z), sig, False
    for v in (0, 1, ORDER - 1, ORDER, FIELD, (1 << 384) - 1):
        yield f"r {v:x}", pub, digest, wire(v) + sig[48:], False
        yield f"s {v:x}", pub, digest, sig[:48] + wire(v), False
        yield f"x {v:x}", wire(v) + pub[48:], digest, sig, False
        yield f"y {v:x}", pub[:48] + wire(v), digest, sig, False
    # Repeat the exact field and order boundary checks from the native test.
    for x in (0, ORDER + 2):
        key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP384R1(), b"\x02" + wire(x))
        y = wire(key.public_numbers().y)
        if x == 0:
            yield "x=0", wire(0) + y, digest, sig, False
            yield "x=p", wire(FIELD) + y, digest, sig, False
        else:
            for z in (0, ORDER):
                yield f"x=n+2 z={z:x}", wire(x) + y, wire(z), wire(2) * 2, True


def cavp(path):
    """NIST 186-4ecdsatestvectors.zip, P-384 PKV, SigGen and SigVer."""
    with ZipFile(path) as archive:
        for name, count in (("PKV", 12), ("SigGen", 15), ("SigVer", 15)):
            text = archive.read(f"186-4ecdsatestvectors/{name}.rsp").decode("ascii").replace("\r", "")
            tag = "[P-384]" if name == "PKV" else "[P-384,SHA-384]"
            records = text.split(tag, 1)[1].split("[", 1)[0].strip().split("\n\n")
            if len(records) != count:
                raise ValueError(f"Unexpected {name} case count {len(records)}")
            for i, record in enumerate(records, 1):
                fields = dict(line.split(" = ", 1) for line in record.splitlines())
                label = f"{name} {i}"
                valid = name == "SigGen" or fields["Result"].startswith("P")
                x, y = (int(fields[k], 16) for k in ("Qx", "Qy"))
                if max(x, y).bit_length() > 384:
                    # Four invalid PKV points need 49-byte coordinates.
                    # Never truncate these to fit the fixed-width API.
                    if name != "PKV" or valid:
                        raise ValueError(f"Unexpected oversized {label}")
                    continue
                pub = wire(x) + wire(y)
                if name == "PKV":
                    if reference(pub, bytes(48), bytes(96))[0] != valid:
                        raise AssertionError(f"OpenSSL key result differs for {label}")
                    yield label, pub, bytes(48), bytes(96), False
                else:
                    digest = sha384(bytes.fromhex(fields["Msg"])).digest()
                    sig = wire(int(fields["R"], 16)) + wire(int(fields["S"], 16))
                    yield label, pub, digest, sig, valid


def arithmetic():
    # Cross the edges of every 32-bit digit, including the sign bit of
    # each digit pair. Keep the extra reduced operands reproducible.
    rng = random.Random(384)
    radix = 1 << 384
    request, expected = bytearray(), bytearray()
    for selector, modulus in enumerate((FIELD, ORDER)):
        inverse = pow(radix, -1, modulus)
        edges = {0, 1, 2, modulus - 2, modulus - 1, modulus // 2, modulus // 2 + 1,
                 radix - modulus}
        for boundary in range(32, 385, 32):
            for bit in (boundary - 1, boundary):
                edges.update((1 << bit) + delta for delta in (-1, 0, 1) if bit < 384)
        extra = ((rng.randrange(modulus), rng.randrange(modulus)) for _ in range(2048))
        for a, b in chain(product(sorted(edges), repeat=2), extra):
            request.extend(bytes([selector]) + wire(a) + wire(b))
            for value in (a + b, a - b, a * b * inverse, a * a * inverse, b * radix):
                expected.extend(wire(value % modulus))
    count = len(request) // 97
    return count, count.to_bytes(4, "big") + request, expected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compiler", nargs="?", default=os.environ.get(
        "FLEXSCRIPT", "flexscript"))
    parser.add_argument("--cavp", type=Path, help="NIST 186-4ecdsatestvectors.zip")
    parser.add_argument("--checked", action="store_true", help="use checked native allocations")
    args = parser.parse_args()
    flags = (["--native-safety", "checked", "--native-allow", "read:0", "--native-allow", "write:1"]
             if args.checked else [])
    cases = list(fixtures())
    if args.cavp:
        extra = list(cavp(args.cavp))
        if len(extra) != 38:
            raise AssertionError("Expected 38 fixed-width NIST cases")
        cases.extend(extra)
    expected = []
    for label, pub, digest, sig, valid in cases:
        result = reference(pub, digest, sig)
        if result[1] != valid:
            raise AssertionError(f"OpenSSL signature result differs for {label}")
        expected.append((label, pub + digest + sig, result))
    count, operands, answers = arithmetic()
    env = dict(os.environ, FLEXSCRIPT_LIB=str(ROOT / "libs"))
    with tempfile.TemporaryDirectory(prefix="flexscript-p384-") as tmp:
        peer = Path(tmp) / "p384"
        for pipeline in ("direct", "ir"):
            subprocess.run([args.compiler, "--native-pipeline", pipeline, *flags,
                            Path(__file__).with_suffix(".flex"), "-o", peer], env=env, check=True)
            for label, data, result in expected:
                actual = subprocess.run([peer], env={"PATH": ""}, input=data, timeout=10,
                                        stdout=subprocess.PIPE, check=True).stdout
                if actual != result:
                    raise AssertionError(f"{pipeline} {label}: {actual!r} != {result!r}")
            print(f"Passed {len(expected)} P-384 validation and verification comparisons ({pipeline})")
            actual = subprocess.run([peer, "--arithmetic"], env={"PATH": ""}, input=operands,
                                    timeout=30, stdout=subprocess.PIPE, check=True).stdout
            if actual != answers:
                pos = next((i for i, (a, b) in enumerate(zip(actual, answers)) if a != b),
                           min(len(actual), len(answers)))
                raise AssertionError(f"{pipeline} P-384 arithmetic case {pos // 240}, byte {pos % 240}")
            print(f"Passed {count} P-384 field and order arithmetic comparisons ({pipeline})")


if __name__ == "__main__":
    main()
