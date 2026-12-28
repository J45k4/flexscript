"""Offline interop for the native verifier. Only this fixture generator uses cryptography."""
import base64
import datetime as dt
import ipaddress
import itertools
from pathlib import Path
import struct
import subprocess
import sys
from typing import NamedTuple

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID, ObjectIdentifier


DER = serialization.Encoding.DER
NOW = 1_800_000_000
BEFORE = dt.datetime(2025, 1, 1, tzinfo=dt.timezone.utc)
AFTER = dt.datetime(2030, 1, 1, tzinfo=dt.timezone.utc)
SERIAL = itertools.count(100)
HOST = b"service.example.test"
MSG = b"CertificateVerify\x00signed\xffbytes"
HASHES = (hashes.SHA256(), hashes.SHA384(), hashes.SHA512())
SERVER = x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH])
CLIENT = x509.ExtendedKeyUsage([ExtendedKeyUsageOID.CLIENT_AUTH])
NAMES = x509.SubjectAlternativeName([
    x509.DNSName(HOST.decode()), x509.DNSName("*.svc.example.test"),
    x509.IPAddress(ipaddress.ip_address("192.0.2.34")),
    x509.IPAddress(ipaddress.ip_address("2001:db8::42")),
])
OPAQUE = x509.UnrecognizedExtension(ObjectIdentifier("1.2.3.4.5"), b"\x05\x00")


class Subject(NamedTuple):
    name: x509.Name
    key: object


def subject(label, key):
    return Subject(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, label)]), key)


def usage(sign=False, ca=False, encrypt=False):
    return x509.KeyUsage(sign, False, encrypt, False, False, ca, ca, False, False)


def pss(digest, mgf=None, salt=None):
    return padding.PSS(mgf=padding.MGF1(mgf or digest),
                       salt_length=digest.digest_size if salt is None else salt)


def issue(target, signer, *, ca=False, depth=None, critical=True, basic=True,
          ku=True, eku=None, names=NAMES, san_critical=False, authority=True,
          extra=(), digest=HASHES[0], pad=None, before=BEFORE, after=AFTER):
    pub = signer.key.public_key()
    key = target.key.public_key()
    builder = (x509.CertificateBuilder().subject_name(target.name).issuer_name(signer.name)
               .serial_number(next(SERIAL)).public_key(key)
               .not_valid_before(before).not_valid_after(after))
    if basic:
        builder = builder.add_extension(x509.BasicConstraints(ca, depth), critical)
    if ku is True:
        ku = usage(ca=True) if ca else usage(sign=True)
    if ku:
        builder = builder.add_extension(ku, True)
    builder = builder.add_extension(x509.SubjectKeyIdentifier.from_public_key(key), False)
    if authority is True:
        authority = x509.AuthorityKeyIdentifier.from_issuer_public_key(pub)
    if authority:
        builder = builder.add_extension(authority, False)
    if eku is None and not ca:
        eku = SERVER
    if eku:
        builder = builder.add_extension(eku, False)
    if names and not ca:
        builder = builder.add_extension(names, san_critical)
    for extension, flag in extra:
        builder = builder.add_extension(extension, flag)
    if isinstance(pub, ed25519.Ed25519PublicKey):
        digest = None
    cert = builder.sign(signer.key, digest, rsa_padding=pad)
    # Check every generated signature independently, including policy negatives.
    if isinstance(pub, ed25519.Ed25519PublicKey):
        pub.verify(cert.signature, cert.tbs_certificate_bytes)
    elif isinstance(pub, ec.EllipticCurvePublicKey):
        pub.verify(cert.signature, cert.tbs_certificate_bytes, ec.ECDSA(digest))
    else:
        pub.verify(cert.signature, cert.tbs_certificate_bytes, pad or padding.PKCS1v15(), digest)
    return cert


def der(cert):
    return cert if isinstance(cert, bytes) else cert.public_bytes(DER)


def edited_ed(cert, signer, old, new):
    """Re-sign a fixed-width policy fixture that the X.509 builder cannot express."""
    tbs = cert.tbs_certificate_bytes
    assert len(old) == len(new) and tbs.count(old) == 1
    changed = tbs.replace(old, new)
    sig = signer.key.sign(changed)
    signer.key.public_key().verify(sig, changed)
    return der(cert).replace(tbs, changed)[:-64] + sig


def vector(label, chain, anchors, kind, *, host=HOST, now=NOW, scheme=0,
           msg=MSG, sig=b"", strict=0, legacy=0):
    pem = b"".join(b"-----BEGIN CERTIFICATE-----\n" + base64.encodebytes(der(c))
                   + b"-----END CERTIFICATE-----\n" for c in anchors)
    header = struct.pack("<6Iq", len(host), len(pem), len(chain), scheme, len(msg), len(sig), now)
    payload = b"".join(struct.pack("<I", len(der(c))) + der(c) for c in chain)
    return label, header + host + pem + msg + sig + payload, bytes([kind, strict, legacy])


def signatures(kind, key):
    if kind == 4:
        yield 0x0807, key.sign(MSG), True
        return
    for i, digest in enumerate(HASHES):
        if kind == 1:
            yield 0x0401 + 256*i, key.sign(MSG, padding.PKCS1v15(), digest), True
            yield 0x0804 + i, key.sign(MSG, pss(digest), digest), True
        else:
            yield 0x0403 + 256*i, key.sign(MSG, ec.ECDSA(digest)), kind == (2, 3, 5)[i]


def algorithm_cases(keys):
    for i, who in enumerate(keys):
        kind = i+1
        signer = keys[(i+1) % len(keys)]
        root = issue(signer, signer, ca=True)
        leaf = issue(who, signer)
        for scheme, sig, strict in signatures(kind, who.key):
            name = f"key {kind}, TLS scheme {scheme:04x}"
            yield vector(name, [leaf], [root], kind, scheme=scheme, sig=sig, strict=strict, legacy=1)
            yield vector(name + " wrong msg", [leaf], [root], kind, scheme=scheme, sig=sig, msg=MSG[:-1])
            yield vector(name + " short sig", [leaf], [root], kind, scheme=scheme, sig=sig[:-1])
        wrong = 0x0401 if kind != 1 else 0x0807
        yield vector(f"key {kind} wrong family", [leaf], [root], kind, scheme=wrong, sig=sig)
        yield vector(f"key {kind} unknown scheme", [leaf], [root], kind, scheme=0xffff, sig=sig)
    # Certificate signatures are independent of the leaf's handshake scheme.
    for i, signer in enumerate(keys):
        if i == 3:
            continue  # Ed25519 has its own digest
        root = issue(signer, signer, ca=True)
        for digest in HASHES:
            pads = (None, pss(digest)) if i == 0 else (None,)
            for pad in pads:
                cert = issue(keys[3], signer, digest=digest, pad=pad)
                yield vector(f"issuer {i+1} {digest.name} PSS={bool(pad)}", [cert], [root], 4)
    signer = keys[0]
    root = issue(signer, signer, ca=True)
    for label, pad in (("MGF1", pss(HASHES[0], mgf=HASHES[1])), ("salt", pss(HASHES[0], salt=20))):
        cert = issue(keys[3], signer, pad=pad)
        yield vector(f"unsupported PSS {label}", [cert], [root], 0)
    # Same-length replacement in both identifiers. The old self-signature
    # bytes are deliberately unusable and have no authority over this store.
    alg = bytes.fromhex("06092a864886f70d01010b")
    old = bytes.fromhex("06092a864886f70d010105")
    assert der(root).count(alg) == 2
    legacy = der(root).replace(alg, old)
    leaf = issue(keys[3], signer)
    yield vector("legacy out-of-band root", [leaf, legacy], [legacy], 4)
    yield vector("legacy peer link", [der(leaf).replace(alg, old)], [root], 0)
    yield vector("inner and outer disagree", [der(leaf).replace(alg, old, 1)], [root], 0)


def identity_cases(keys):
    issuer, leaf_key = keys[1], keys[3]
    root = issue(issuer, issuer, ca=True)
    leaf = issue(leaf_key, issuer)
    for host in (b"SERVICE.Example.TEST", b"Host.sVc.example.test", b"192.0.2.34",
                 b"2001:db8::42", b"2001:0DB8:0:0:0000:0:0:0042"):
        yield vector(f"match {host!r}", [leaf], [root], 4, host=host)
    for host in (b"", b"service.example.test.", b"service.example.test\0", b"svc.example.test",
                 b"a.b.svc.example.test", b"*.svc.example.test", b"cn-only.example.test",
                 b"192.0.2.35", b"192.00.2.34", b"::ffff:192.0.2.34", b"2001:db8::43",
                 b"[2001:db8::42]", b"2001:db8::42%1"):
        yield vector(f"reject {host!r}", [leaf], [root], 0, host=host)
    for label, name in (("partial wildcard", "ab*.example.test"), ("shallow wildcard", "*.test"),
                        ("NUL", "a\0.example.test"), ("empty label", "a..test")):
        bad = x509.SubjectAlternativeName([*NAMES, x509.DNSName(name)])
        yield vector(f"invalid SAN after match {label}", [issue(leaf_key, issuer, names=bad)], [root], 0)
    mixed = x509.SubjectAlternativeName([x509.RFC822Name("test@example.test"),
                                        x509.UniformResourceIdentifier("https://elsewhere.test/"), *NAMES])
    yield vector("noncritical mixed SAN", [issue(leaf_key, issuer, names=mixed)], [root], 4)
    empty = Subject(x509.Name([]), leaf_key.key)
    for critical in (False, True):
        cert = issue(empty, issuer, san_critical=critical)
        yield vector(f"empty subject, SAN critical={critical}", [cert], [root], 4 if critical else 0)
    cn = subject(HOST.decode(), leaf_key.key)
    yield vector("no CN fallback", [issue(cn, issuer, names=None)], [root], 0)


def policy_cases(keys):
    issuer, middle, leaf_key = keys[1], keys[2], keys[3]
    root = issue(issuer, issuer, ca=True)
    leaf = issue(leaf_key, issuer)
    for when, kind in ((int(BEFORE.timestamp())-1, 0), (int(BEFORE.timestamp()), 4),
                       (int(AFTER.timestamp()), 4), (int(AFTER.timestamp())+1, 0)):
        yield vector(f"validity {when}", [leaf], [root], kind, now=when)
    future = dt.datetime(2029, 1, 1, tzinfo=dt.timezone.utc)
    yield vector("future anchor", [leaf], [issue(issuer, issuer, ca=True, before=future)], 0)
    yield vector("leaf without optional usage or BC",
                 [issue(leaf_key, issuer, ku=False, eku=False, basic=False)], [root], 4)
    yield vector("unknown noncritical", [issue(leaf_key, issuer, extra=[(OPAQUE, False)])], [root], 4)
    constraints = x509.NameConstraints([x509.DNSName(".example.test")], None)
    feature = x509.TLSFeature([x509.TLSFeatureType.status_request])
    bad_id = x509.AuthorityKeyIdentifier(b"bad", None, None)
    for label, options in [
        ("client only", dict(eku=CLIENT)), ("no digitalSignature", dict(ku=usage(encrypt=True))),
        ("leaf keyCertSign", dict(ku=usage(sign=True, ca=True))),
        ("unknown critical", dict(extra=[(OPAQUE, True)])), ("must staple", dict(extra=[(feature, False)])),
        ("unsupported constraints", dict(extra=[(constraints, False)])), ("AKI mismatch", dict(authority=bad_id)),
        ("leaf not yet valid", dict(before=future)),
    ]:
        yield vector(label, [issue(leaf_key, issuer, **options)], [root], 0)
    mid = issue(middle, issuer, ca=True)
    issued = issue(leaf_key, middle)
    for label, options in [
        ("BC absent", dict(basic=False)), ("no keyCertSign", dict(ku=usage(sign=True))),
        ("CA EKU client only", dict(eku=CLIENT)), ("CA not yet valid", dict(before=future)),
        ("CA unknown critical", dict(extra=[(OPAQUE, True)])),
        ("CA name constraints", dict(extra=[(constraints, True)])),
    ]:
        unsuitable = issue(middle, issuer, ca=True, **options)
        yield vector(label + " intermediate", [issued, unsuitable], [root], 0)
        yield vector(label + " anchor", [issued], [unsuitable], 0)
    basic = issue(middle, issuer, ca=True, critical=False)
    yield vector("noncritical CA BC", [issued, basic], [root], 0)
    yield vector("noncritical trusted BC", [issued], [basic], 4)
    yield vector("non-CA issuer", [issued, issue(middle, issuer)], [root], 0)
    yield vector("leaf cannot serve as anchor", [leaf], [leaf], 0)
    yield vector("repeated key", [issue(issuer, issuer)], [root], 0)
    yield vector("wrong issuer name", [leaf], [issue(subject("Other", issuer.key), issuer, ca=True)], 0)
    yield vector("trailing bytes", [der(leaf)+b"\x00"], [root], 0)
    yield vector("short leaf", [der(leaf)[:-1]], [root], 0)
    yield vector("bad signature", [der(leaf)[:-1]+bytes([der(leaf)[-1] ^ 1])], [root], 0)
    yield vector("untrusted root sent by server", [issued, mid, root], [issue(keys[0], keys[0], ca=True)], 0)
    for delta in (0, 1):
        aki = x509.AuthorityKeyIdentifier(None, [x509.DirectoryName(issuer.name)], mid.serial_number+delta)
        cert = issue(leaf_key, middle, authority=aki)
        yield vector(f"authority serial delta {delta}", [cert, mid], [root], 4 if not delta else 0)
    # Keep these Ed25519 signatures valid even when the TBS encoding
    # violates extension or SAN policy.
    signer = keys[3]
    root = issue(signer, signer, ca=True)
    second = x509.UnrecognizedExtension(ObjectIdentifier("1.2.3.4.6"), b"\x05\x00")
    cert = issue(keys[1], signer, extra=[(OPAQUE, False), (second, False)])
    yield vector("distinct unknown extensions", [cert], [root], 2)
    for label, src, dst in [
        ("duplicate OID", "06042a030406", "06042a030405"),
        ("explicit default false", "0603551d130101ff", "0603551d13010100"),
        ("malformed IP entry after match", "82122a2e7376632e", "87122a2e7376632e"),
    ]:
        bad = edited_ed(cert, signer, bytes.fromhex(src), bytes.fromhex(dst))
        yield vector(label, [bad], [root], 0)


def path_cases(keys):
    a, b, m, leaf_key = keys
    root_a, root_b = issue(a, a, ca=True, depth=1), issue(b, b, ca=True)
    by_a, by_b = issue(m, a, ca=True, depth=0), issue(m, b, ca=True)
    leaf = issue(leaf_key, m)
    yield vector("cross-signed, second path trusted", [leaf, by_b, by_a], [root_a], 4)
    yield vector("cross-signed, reverse trust", [leaf, by_a, by_b], [root_b], 4)
    yield vector("cross-signed, root in peer list", [leaf, root_b, by_b, by_a], [root_a, root_b], 4)
    yield vector("cross-signed, no trust route", [leaf, by_b, root_b], [root_a], 0)
    yield vector("non-self-issued anchor", [leaf], [by_a], 4)
    short = issue(a, a, ca=True, depth=0)
    yield vector("anchor pathLen zero", [leaf, by_a], [short], 0)
    yield vector("alternative after pathLen rejection", [leaf, by_a, by_b], [short, root_b], 4)
    yield vector("duplicate subjects in store", [leaf, by_a], [short, root_a], 4)
    yield vector("large unrelated store", [leaf, by_a], [root_b]*96+[root_a], 4)
    changed = der(by_a)[:-1] + bytes([der(by_a)[-1] ^ 1])
    yield vector("cache separates children", [leaf, changed, by_a], [root_a], 4)
    # Both anchors have the right Name but only one has the signing key.
    decoy = subject("Root A", ec.generate_private_key(ec.SECP256R1()))
    same_name = issue(decoy, decoy, ca=True)
    direct = issue(leaf_key, decoy, authority=False)
    alternative = subject("Root A", b.key)
    other = issue(alternative, alternative, ca=True)
    yield vector("second matching subject", [direct], [other, same_name], 4)
    yield vector("repeated issuer key", [direct], [other]*96+[same_name], 4)
    yield vector("untrusted matching subject", [direct, same_name], [other], 0)
    # All keys are distinct but the names and algorithms agree. The last
    # available signature check can authenticate. A 65th cannot be spent.
    decoys = []
    for _ in range(64):
        dummy = Subject(decoy.name, ec.generate_private_key(ec.SECP256R1()))
        decoys.append(issue(dummy, dummy, ca=True))
    yield vector("64th check", [direct], [*decoys[:63], same_name], 4)
    yield vector("exhausted search", [direct], [*decoys, same_name], 0)
    # Self-issued CA rollover costs no pathLen. Both names match the
    # anchor but the leaf's AKI selects the newer key.
    rollover = Subject(a.name, m.key)
    next_ca = issue(rollover, a, ca=True)
    yield vector("self-issued rollover", [issue(leaf_key, rollover), next_ca], [short], 4)
    sub = subject("Subordinate", ec.generate_private_key(ec.SECP256R1()))
    sub_ca = issue(sub, m, ca=True)
    sub_leaf = issue(leaf_key, sub)
    long_root = issue(a, a, ca=True, depth=2)
    yield vector("intermediate pathLen zero", [sub_leaf, sub_ca, by_a], [long_root], 0)
    long_mid = issue(m, a, ca=True, depth=1)
    yield vector("unordered issuers", [sub_leaf, long_mid, sub_ca], [long_root], 4)
    # Reach the exact peer count bound with a real, distinct-key path.
    parent, cas = b, []
    for i in range(15):
        node = subject(f"CA {i}", ec.generate_private_key(ec.SECP256R1()))
        cas.append(issue(node, parent, ca=True))
        parent = node
    yield vector("sixteen peer certificates", [issue(leaf_key, parent), *reversed(cas)], [root_b], 4)


def cases():
    keys = [subject("Root A", rsa.generate_private_key(65537, 2048)),
            subject("Root B", ec.generate_private_key(ec.SECP256R1())),
            subject("Issuer", ec.generate_private_key(ec.SECP384R1())),
            subject("cn-only.example.test", ed25519.Ed25519PrivateKey.generate())]
    yield from algorithm_cases([*keys, subject("P-521 issuer", ec.generate_private_key(ec.SECP521R1()))])
    yield from identity_cases(keys)
    yield from policy_cases(keys)
    yield from path_cases(keys)


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: verify.py <native-test-binary> [...]")
    fixtures = list(cases())
    for arg in sys.argv[1:]:
        binary = Path(arg).resolve()
        for label, request, expected in fixtures:
            proc = subprocess.run([binary], env={"PATH": ""}, input=request, capture_output=True, timeout=30)
            if proc.returncode or proc.stdout != expected:
                raise AssertionError(f"{arg} {label}: exit {proc.returncode}, expected {expected!r}, "
                                     f"got {proc.stdout!r} {proc.stderr!r}")
        print(f"{arg} passed {len(fixtures)} native verifier cases")


if __name__ == "__main__":
    main()
