"""Offline RSA signature and PSS encoding interop for both native pipelines."""

import argparse
import datetime
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile

from cryptography import x509
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import padding, rsa


ROOT = Path(__file__).resolve().parents[2]
HASHES = (hashes.SHA256(), hashes.SHA384(), hashes.SHA512())
CAVP_SHA256 = "8405aeb3572a4f98ed4b1a3ccb3f2f49e725462dd28ec4759d6a15d88855d19c"
# Group headers give the salt lengths in SHA-256, SHA-384, SHA-512 order.
CAVP_SALTS = {
    "SigGenPSS": {256: (20, 25, 30), 384: (32, 48, 62)},
    "SigVerPSS": {256: (32, 48, 64), 384: (0, 24, 0)},
}


def case(label, modulus, e, scheme, message, signature, valid=True, mode=0):
    header = struct.pack(">6I", mode, e, scheme, len(modulus), len(message), len(signature))
    return label, header + modulus + message + signature, bytes([valid])


def certificate(key, digest, pad):
    name = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, "rsa.test")])
    start = datetime.datetime(2025, 1, 1, tzinfo=datetime.timezone.utc)
    builder = (x509.CertificateBuilder().issuer_name(name).subject_name(name)
               .serial_number(42).not_valid_before(start)
               .not_valid_after(start + datetime.timedelta(days=90))
               .public_key(key.public_key()))
    return builder.sign(key, digest, rsa_padding=pad)


def signatures(extended):
    # These ephemeral signing keys stay in the Python process. The native
    # peer receives public inputs only. Include incomplete top limbs.
    profiles = [(2048, 65537), (2050, 3), (2052, 65537), (2054, 65537),
                (3072, 65537), (4096, 65537)]
    if extended:
        profiles.append((8192, 65537))
    for bits, e in profiles:
        key = rsa.generate_private_key(public_exponent=e, key_size=bits)
        pub = key.public_key().public_numbers()
        if pub.n.bit_length() != bits:
            raise RuntimeError(f"peer did not generate {bits}-bit key")
        m = pub.n.to_bytes((bits + 7) // 8, "big")
        for i, digest in enumerate(HASHES):
            h = digest.digest_size
            pkcs, pss = 0x0401 + 256 * i, 0x0804 + i
            for scheme, pad in ((pkcs, padding.PKCS1v15()),
                                (pss, padding.PSS(mgf=padding.MGF1(digest), salt_length=h))):
                label = f"{bits} bits scheme {scheme:#06x}"
                if scheme == pkcs:
                    # TLS 1.2 randoms followed by ServerECDHParams.
                    msg = bytes(range(64)) + bytes.fromhex("03001d20") + bytes(range(32))
                else:
                    # TLS 1.3 server CertificateVerify with a SHA-256 transcript.
                    msg = b" " * 64 + b"TLS 1.3, server CertificateVerify\0" + bytes(range(32))
                sig = key.sign(msg, pad, digest)
                yield case(label, m, e, scheme, msg, sig)
                if bits == 8192:
                    yield case(label + " message mismatch", m, e, scheme, msg + b"!", sig, False)
                if bits == 2050:
                    yield case(label + " shortened", m, e, scheme, msg, sig[1:], False)
                if bits != 2048:
                    continue
                cert = certificate(key, digest, pad)
                yield case(label + " certificate", m, e, scheme,
                           cert.tbs_certificate_bytes, cert.signature)
                for content in (b"", bytes(range(256)) * 256):
                    yield case(f"{label} message length {len(content)}", m, e, scheme,
                               content, key.sign(content, pad, digest))
                other = 0x0401 + ((i + 1) % 3) * 256 if scheme == pkcs else 0x0804 + (i + 1) % 3
                yield case(label + " hash mismatch", m, e, other, msg, sig, False)
                yield case(label + " DER sign", b"\0" + m, e, scheme, msg, sig, False)
                yield case(label + " overlong", m, e, scheme, msg, b"\0" + sig, False)
                if scheme == pss:
                    for salt in (0, h - 1, h + 1, padding.PSS.MAX_LENGTH):
                        wrong = padding.PSS(mgf=padding.MGF1(digest), salt_length=salt)
                        yield case(label + " salt length", m, e, scheme, msg,
                                   key.sign(msg, wrong, digest), False)
                    wrong = padding.PSS(mgf=padding.MGF1(HASHES[(i + 1) % 3]), salt_length=h)
                    yield case(label + " MGF hash", m, e, scheme, msg,
                               key.sign(msg, wrong, digest), False)


def cavp(path):
    """Public verification fields of the 2048/3072-bit SHA-2 CAVP cases."""
    if hashlib.sha256(path.read_bytes()).hexdigest() != CAVP_SHA256:
        raise ValueError("Expected the NIST 186-3rsatestvectors.zip listed in libs/crypto/rsa.md")
    names = ("SHA256", "SHA384", "SHA512")
    with zipfile.ZipFile(path) as archive:
        for kind in ("SigGen15", "SigVer15", "SigGenPSS", "SigVerPSS"):
            fields = {}
            last = "S" if kind.startswith("SigGen") else "Result"
            for number, line in enumerate(archive.read(kind + "_186-3.rsp").decode().splitlines(), 1):
                key, _, value = line.partition(" = ")
                if key not in ("n", "e", "SHAAlg", "Msg", "S", "Result"):
                    continue
                fields[key] = value.strip()
                if key != last or fields["SHAAlg"] not in names:
                    continue
                m = bytes.fromhex(fields["n"])
                if len(m) < 256:
                    continue
                i = names.index(fields["SHAAlg"])
                valid = fields.get("Result", "P").startswith("P")
                scheme = 0x0401 + 256 * i
                if kind.endswith("PSS"):
                    scheme = 0x0804 + i
                    valid = valid and CAVP_SALTS[kind][len(m)][i] == HASHES[i].digest_size
                # SigVer15 omits leading zero hex digits on some fields.
                msg = bytes.fromhex(fields["Msg"].zfill(256))
                sig = bytes.fromhex(fields["S"].zfill(2 * len(m)))
                yield case(f"{kind} line {number}", m, int(fields["e"], 16), scheme, msg, sig, valid)


def encodings():
    # RFC 8017 section 9.1.1 and Appendix B.2.1 using hashlib. Test the
    # decoder directly for every bit alignment, full and partial MGF1
    # blocks, and the maximum supported width without generating huge keys.
    msg = b"PSS encoding test"
    for bits in (*range(2048, 2056), 2058, 2306, 2314, 4095, 8191, 8192):
        k = (bits + 7) // 8
        length = (bits - 1 + 7) // 8
        # Only the width and leading octet enter the decoder in mode 1.
        m = ((1 << (bits - 1)) | 1).to_bytes(k, "big")
        for i, digest in enumerate(HASHES):
            scheme = 0x0804 + i
            label = f"EMSA-PSS {bits} bits {digest.name}"
            hash_fn = getattr(hashlib, digest.name)
            h = digest.digest_size
            salt = bytes(range(h))
            tag = hash_fn(bytes(8) + hash_fn(msg).digest() + salt).digest()
            db = bytes(length - 2 * h - 2) + b"\x01" + salt
            mask = b"".join(hash_fn(tag + j.to_bytes(4, "big")).digest()
                            for j in range((len(db) + h - 1) // h))
            masked = bytearray(x ^ y for x, y in zip(db, mask))
            masked[0] &= 255 >> (8 * length - (bits - 1))
            em = bytes(k - length) + masked + tag + b"\xbc"
            yield case(label, m, 65537, scheme, msg, em, mode=1)
            bad = bytes([em[0] | (1 << ((bits - 1) % 8))]) + em[1:]
            yield case(label + " unused bit", m, 65537, scheme, msg, bad, False, mode=1)


def compile_native(compiler, pipeline, source, output, safety="raw"):
    subprocess.run([compiler, "--native-pipeline", pipeline, "--native-safety", safety,
                    source, "-o", output],
                   env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
    headers = subprocess.check_output(["readelf", "-lW", output], text=True)
    if "INTERP" in headers or "DYNAMIC" in headers:
        raise AssertionError(f"{pipeline} {source.name} requires dynamic linking")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("compiler", nargs="?", default=os.environ.get(
        "FLEXSCRIPT", "flexscript"))
    parser.add_argument("--extended", type=Path, metavar="CAVP_ZIP",
                        help="include 336 NIST RSA cases and an ephemeral 8192-bit key")
    args = parser.parse_args()
    signed, encoded = list(signatures(args.extended is not None)), list(encodings())
    if args.extended:
        published = list(cavp(args.extended))
        if len(published) != 336:
            raise AssertionError(f"Expected 336 CAVP cases, got {len(published)}")
        signed.extend(published)
    with tempfile.TemporaryDirectory(prefix="flexscript-rsa-") as directory:
        native, peer = Path(directory) / "native", Path(directory) / "peer"
        for pipeline in ("direct", "ir"):
            for safety in ("raw", "checked"):
                compile_native(args.compiler, pipeline, ROOT / "libs/tls/tests/rsa.flex", native, safety)
                options = ["--checked-objects"] if safety == "checked" else []
                subprocess.run([native, *options], env={"PATH": ""}, check=True, timeout=15)
            compile_native(args.compiler, pipeline, ROOT / "tests/https/rsa-peer.flex", peer)
            for label, request, expected in signed + encoded:
                result = subprocess.run([peer], env={"PATH": ""}, input=request,
                                        stdout=subprocess.PIPE, check=True, timeout=15)
                if result.stdout != expected:
                    raise AssertionError(f"{pipeline} {label}: {result.stdout!r} != {expected!r}")
            print(f"Passed raw and checked RSA tests, {len(signed)} signature and "
                  f"{len(encoded)} encoding cases ({pipeline})")


if __name__ == "__main__":
    main()
