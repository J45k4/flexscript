"""Compare public P-521 verification with OpenSSL and arithmetic with Python integers."""
import argparse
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
ORDER = int("01ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
            "fa51868783bf2f966b7fcc0148f709a5d03bb5c9b8899c47aebb6fb71e91386409", 16)
FIELD = 2**521 - 1
HASHES = (hashes.SHA1(), hashes.SHA224(), hashes.SHA256(), hashes.SHA384(), hashes.SHA512())


def wire(value):
    return value.to_bytes(66, "big")


def reference(pub, digest, sig):
    """OpenSSL checks the original digest length. Only the Flexscript peer gets padding."""
    try:
        key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP521R1(), b"\x04" + pub)
    except ValueError:
        return bytes((0, 0))
    der = utils.encode_dss_signature(int.from_bytes(sig[:66], "big"),
                                     int.from_bytes(sig[66:], "big"))
    algorithm = next(h for h in HASHES if h.digest_size == len(digest))
    try:
        key.verify(der, digest, ec.ECDSA(utils.Prehashed(algorithm)))
    except InvalidSignature:
        return bytes((1, 0))
    return bytes((1, 1))


def point(x, parity=0):
    encoded = bytes([2 + parity]) + wire(x)
    key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP521R1(), encoded)
    return wire(x) + wire(key.public_numbers().y)


def fixtures():
    # e-Szigno TLS Root CA 2023, self-signature over TBSCertificate.
    # SHA-256 fingerprint b49141502d00663d740f2e7ec340c52800962666121a36d09cf7dd2b90384fb4.
    pub = bytes.fromhex(
        "00680fdfa27c3caa7488610a8dc24ca5012214d4f76077429c0a3860a18c673eb363e9fa91b08b4be639df02c230015200bfdf8ced59ad3265ab095950b519c2681c"
        "00e0055fda50261cc3ac0422c53a4defe9575836a3c11953100ad1cd3fef4b351a438f42134cb92c1a9cbe30b6c4dedc4b9de4a43ccb2ed9addfdf7d09df2e92ffa1")
    digest = bytes.fromhex(
        "8ed4dd72b8f62e39cc5ad81166a1c97af704cffeb135d4dbf14e3b75da23bc27be191e288a7b96123bbec49bb879bcb4be9d4a561d56a0d463dd7aa01edaffb0")
    sig = bytes.fromhex(
        "012ddaaef52e78b666b89fb6707f6674cfec8e7cfec001799ace5202e7c3d10c7a6dcbb55eee17a49bdb0476ee2929e8affbadac52f4d72bd6778410bdc5d2286834"
        "0035765a75f3928608f5b21e0af6650bda76c752ff0b1e80702230c333db18ed84d78becedd3a86381b5567c47c756309468736bd22ea9b9d92c1c29bd0cbab9658b")
    yield "e-Szigno", pub, digest, sig, True
    for z in (0, 1, 1 << 511, (1 << 512) - 1):
        yield f"digest {z:x}", pub, z.to_bytes(64, "big"), sig, False
    for v in (0, 1, ORDER - 1, ORDER, FIELD, FIELD + 1, (1 << 528) - 1):
        yield f"r {v:x}", pub, digest, wire(v) + sig[66:], False
        yield f"s {v:x}", pub, digest, sig[:66] + wire(v), False
        yield f"x {v:x}", wire(v) + pub[66:], digest, sig, False
        yield f"y {v:x}", pub[:66] + wire(v), digest, sig, False

    # Disposable public points with a known verification result. For z=0
    # and r=s=x mod n, the verification sum is Q. Both signs of y work.
    # No private input or signer is needed.
    rng = random.Random(521)
    coords = [1, 2, ORDER + 1, ORDER + 4, FIELD - 1]
    while len(coords) < 21:
        x = rng.randrange(1, FIELD)
        try:
            point(x)
        except ValueError:
            continue
        coords.append(x)
    for i, x in enumerate(coords):
        q = point(x, i & 1)
        r = x % ORDER
        yield f"point {i}", q, bytes(64), wire(r) * 2, True
        yield f"opposite s {i}", q, bytes(64), wire(r) + wire(ORDER - r), True
        yield f"changed digest {i}", q, digest, wire(r) * 2, False
    q = point(0)
    yield "x=0", q, digest, sig, False
    yield "x=p", wire(FIELD) + q[66:], digest, sig, False
    q = point(ORDER + 1)
    yield "r=n+1", q, bytes(64), wire(ORDER + 1) + wire(1), False
    yield "s=n+1", q, bytes(64), wire(1) + wire(ORDER + 1), False


def cavp(path):
    """Every P-521 PKV, SigGen and SigVer record in NIST's FIPS 186-4 archive."""
    with ZipFile(path) as archive:
        for name in ("PKV", "SigGen", "SigVer"):
            text = archive.read(f"186-4ecdsatestvectors/{name}.rsp").decode("ascii").replace("\r", "")
            algorithms = {"PKV": (None,), "SigGen": HASHES[1:], "SigVer": HASHES}[name]
            for h in algorithms:
                tag = "[P-521]" if h is None else f"[P-521,SHA-{h.name[3:]}]"
                records = text.split(tag, 1)[1].split("[", 1)[0].strip().split("\n\n")
                if len(records) != (12 if h is None else 15):
                    raise ValueError(f"Unexpected {name} {tag} case count {len(records)}")
                for i, record in enumerate(records, 1):
                    fields = dict(line.split(" = ", 1) for line in record.splitlines())
                    label = f"{name} {tag} {i}"
                    valid = name == "SigGen" or fields["Result"].startswith("P")
                    pub = wire(int(fields["Qx"], 16)) + wire(int(fields["Qy"], 16))
                    if h is None:
                        if reference(pub, bytes(64), bytes(132))[0] != valid:
                            raise AssertionError(f"OpenSSL key result differs for {label}")
                        yield label, pub, bytes(64), bytes(132), False
                    else:
                        digest = hashes.Hash(h)
                        digest.update(bytes.fromhex(fields["Msg"]))
                        sig = wire(int(fields["R"], 16)) + wire(int(fields["S"], 16))
                        yield label, pub, digest.finalize(), sig, valid


def arithmetic():
    # Cross the edges of each 32-bit digit, including the partial top
    # digit. The Montgomery radix has 17 full digits.
    rng = random.Random(521)
    radix = 1 << 544
    request, expected = bytearray(), bytearray()
    for selector, modulus in enumerate((FIELD, ORDER)):
        inverse = pow(radix, -1, modulus)
        edges = {0, 1, 2, modulus - 2, modulus - 1, modulus // 2, modulus // 2 + 1,
                 radix % modulus, radix**2 % modulus}
        for boundary in (*range(32, 513, 32), 520):
            for bit in (boundary - 1, boundary):
                edges.update((1 << bit) + delta for delta in (-1, 0, 1))
        extra = ((rng.randrange(modulus), rng.randrange(modulus)) for _ in range(2048))
        for a, b in chain(product(sorted(edges), repeat=2), extra):
            request.extend(bytes([selector]) + wire(a) + wire(b))
            for value in (a + b, a - b, a * b * inverse, a * a * inverse, b * radix):
                expected.extend(wire(value % modulus))
    count = len(request) // 133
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
        cases.extend(cavp(args.cavp))
    expected = []
    for label, pub, digest, sig, valid in cases:
        result = reference(pub, digest, sig)
        if result[1] != valid:
            raise AssertionError(f"OpenSSL signature result differs for {label}")
        if len(pub) != 132 or len(sig) != 132 or len(digest) > 64:
            raise ValueError(f"Wrong buffer size for {label}")
        expected.append((label, pub + digest.rjust(64, b"\0") + sig, result))
    count, operands, answers = arithmetic()
    env = dict(os.environ, FLEXSCRIPT_LIB=str(ROOT / "libs"))
    with tempfile.TemporaryDirectory(prefix="flexscript-p521-") as tmp:
        peer = Path(tmp) / "p521"
        for pipeline in ("direct", "ir"):
            subprocess.run([args.compiler, "--native-pipeline", pipeline, *flags,
                            Path(__file__).with_suffix(".flex"), "-o", peer], env=env, check=True)
            for label, data, result in expected:
                actual = subprocess.run([peer], env={"PATH": ""}, input=data, timeout=10,
                                        stdout=subprocess.PIPE, check=True).stdout
                if actual != result:
                    raise AssertionError(f"{pipeline} {label}: {actual!r} != {result!r}")
            print(f"Passed {len(expected)} P-521 validation and verification comparisons ({pipeline})")
            actual = subprocess.run([peer, "--arithmetic"], env={"PATH": ""}, input=operands,
                                    timeout=60, stdout=subprocess.PIPE, check=True).stdout
            if actual != answers:
                pos = next((i for i, (a, b) in enumerate(zip(actual, answers)) if a != b),
                           min(len(actual), len(answers)))
                raise AssertionError(f"{pipeline} P-521 arithmetic case {pos // 330}, byte {pos % 330}")
            print(f"Passed {count} P-521 field and order arithmetic comparisons ({pipeline})")


if __name__ == "__main__":
    main()
