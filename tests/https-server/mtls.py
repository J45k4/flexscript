"""Offline mTLS comparison. Only this test process uses cryptography and OpenSSL."""
import base64
import datetime as dt
import hashlib
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory

from cryptography import x509
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa
from cryptography.x509.oid import ExtendedKeyUsageOID as EKU, ObjectIdentifier

# Reuse the web-verifier's independent issuer and signature checks.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "https"))
import verify as pki


V12, V13 = 0x0303, 0x0304
MODERN = (0x0403, 0x0503, 0x0603, 0x0807, 0x0804, 0x0805, 0x0806)
ALL = (*MODERN, 0x0401, 0x0501, 0x0601)
BOTH = x509.ExtendedKeyUsage([EKU.SERVER_AUTH, EKU.CLIENT_AUTH])
ANY = x509.ExtendedKeyUsage([EKU.ANY_EXTENDED_KEY_USAGE])


def u16(n):
    return n.to_bytes(2, "big")


def vec(b, width=2):
    return len(b).to_bytes(width, "big") + b


def handshake(kind, body):
    return bytes([kind]) + vec(body, 3)


def request(version):
    algorithms = vec(b"".join(map(u16, ALL)))
    if version == V12:
        return handshake(13, vec(bytes([1, 64]), 1) + algorithms + vec(b""))
    if version == V13:
        modern = vec(b"".join(map(u16, MODERN)))
        return handshake(13, b"\0" + vec(u16(13) + vec(modern) + u16(50) + vec(algorithms)))
    return b""


def certificate(version, chain, *, ctx=b"", ext=b""):
    entries = b"".join(vec(pki.der(c), 3) + (vec(ext) if version == V13 else b"") for c in chain)
    return handshake(11, (vec(ctx, 1) if version == V13 else b"") + vec(entries, 3))


def pem(certs):
    return b"".join(b"-----BEGIN CERTIFICATE-----\n" + base64.encodebytes(pki.der(c))
                    + b"-----END CERTIFICATE-----\n" for c in certs)


def vector(label, version, chain, anchors, kind, *, now=pki.NOW, cert=None,
           cv=b"", msg=b"", valid=False):
    roots = pem(anchors)
    if cert is None:
        cert = certificate(version, chain)
    header = struct.pack("<5Iq", version, len(roots), len(cert), len(cv), len(msg), now)
    result = request(version)
    fingerprint = hashlib.sha256(pki.der(chain[0])).digest() if kind else bytes(32)
    expected = vec(result, 1).ljust(54, b"\0") + bytes([kind, valid]) + fingerprint
    return f"{version:04x} {label}", header + roots + cert + cv + msg, expected


def openssl_check(work, label, chain, anchors, valid):
    # -trusted disables the host CA paths. Only public, disposable
    # certificates cross this boundary, and no private key is written.
    root, middle, leaf = (work / f"{name}.pem" for name in ("root", "middle", "leaf"))
    root.write_bytes(pem(anchors))
    leaf.write_bytes(pem(chain[:1]))
    args = ["openssl", "verify", "-purpose", "sslclient", "-attime", str(pki.NOW), "-trusted", root]
    if len(chain) > 1:
        middle.write_bytes(pem(chain[1:]))
        args += ["-untrusted", middle]
    proc = subprocess.run([*args, leaf], capture_output=True, timeout=15)
    if (proc.returncode == 0) != valid or proc.returncode not in (0, 2):
        raise AssertionError(f"OpenSSL {label} returned {proc.returncode}: {proc.stdout!r} {proc.stderr!r}")


def client(who, issuer, **kw):
    return pki.issue(who, issuer, **{"eku": pki.CLIENT, "names": None, **kw})


def ca(who, issuer, **kw):
    return pki.issue(who, issuer, ca=True, **{"eku": pki.CLIENT, **kw})


def policy_cases(work, issuer, middle, who):
    root, mid = ca(issuer, issuer, depth=1), ca(middle, issuer, depth=0)
    leaf, direct = client(who, middle), client(who, issuer)
    future = dt.datetime(2029, 1, 1, tzinfo=dt.timezone.utc)
    past = dt.datetime(2026, 1, 1, tzinfo=dt.timezone.utc)
    cases = [
        ("named, no SAN", [leaf, mid], [root], True),
        ("both EKUs", [client(who, issuer, eku=BOTH)], [root], True),
        ("unrestricted EKU", [client(who, issuer, eku=False)], [root], True),
        ("unrestricted keyUsage", [client(who, issuer, ku=False)], [root], True),
        ("unrestricted CA", [direct], [ca(issuer, issuer, eku=False)], True),
        ("server-only leaf", [client(who, issuer, eku=pki.SERVER, names=pki.NAMES)], [root], False),
        ("no digitalSignature", [client(who, issuer, ku=pki.usage(encrypt=True))], [root], False),
        ("future leaf", [client(who, issuer, before=future)], [root], False),
        ("expired leaf", [client(who, issuer, after=past)], [root], False),
        ("non-CA issuer", [leaf, client(middle, issuer)], [root], False),
        ("pathLen", [leaf, mid], [ca(issuer, issuer, depth=0)], False),
        ("missing issuer", [leaf], [root], False),
        ("untrusted peer root", [leaf, mid, root], [ca(who, who)], False),
    ]
    for label, kwargs in [
        ("serverAuth", dict(eku=pki.SERVER)), ("no keyCertSign", dict(ku=pki.usage(sign=True))),
        ("future", dict(before=future)), ("expired", dict(after=past)),
    ]:
        cases.append((f"{label} CA", [leaf, ca(middle, issuer, **kwargs)], [root], False))
        cases.append((f"{label} anchor", [leaf, mid], [ca(issuer, issuer, **kwargs)], False))
    for label, chain, anchors, ok in cases:
        openssl_check(work, label, chain, anchors, ok)
        for version in (V12, V13):
            yield vector(label, version, chain, anchors, 2 if ok else 0)

    empty = pki.Subject(x509.Name([]), who.key)
    uris = x509.SubjectAlternativeName([x509.UniformResourceIdentifier("spiffe://example.test/workload")])
    bad_name = x509.SubjectAlternativeName([*pki.NAMES, x509.DNSName("bad..test")])
    bad_aki = x509.AuthorityKeyIdentifier(b"wrong issuer", None, None)
    for label, item, ok in [
        ("empty name", client(empty, issuer), False),
        ("empty, noncritical SAN", client(empty, issuer, names=pki.NAMES), False),
        ("empty, critical SAN", client(empty, issuer, names=pki.NAMES, san_critical=True), True),
        ("URI only", client(who, issuer, names=uris), True),
        ("bad SAN tail", client(who, issuer, names=bad_name), False),
        ("keyCertSign leaf", client(who, issuer, ku=pki.usage(sign=True, ca=True)), False),
        ("CA as leaf", ca(who, issuer, ku=pki.usage(sign=True, ca=True)), False),
        ("any EKU alone", client(who, issuer, eku=ANY), False),
        ("AKI mismatch", client(who, issuer, authority=bad_aki), False),
        ("repeated key", client(issuer, issuer), False),
        ("critical opaque", client(who, issuer, extra=[(pki.OPAQUE, True)]), False),
        ("opaque", client(who, issuer, extra=[(pki.OPAQUE, False)]), True),
        ("trailing DER", pki.der(direct) + b"\0", False),
        ("truncated DER", pki.der(direct)[:-1], False),
        ("bad issuer signature", flip(pki.der(direct), -1), False),
    ]:
        yield vector(label, V13, [item], [root], 2 if ok else 0)
    for label, kwargs in [("no basicConstraints", dict(basic=False)), ("any EKU alone", dict(eku=ANY))]:
        yield vector(label + " CA", V12, [leaf, ca(middle, issuer, **kwargs)], [root], 0)
        yield vector(label + " anchor", V13, [leaf, mid], [ca(issuer, issuer, **kwargs)], 0)
    yield vector("noncritical peer CA", V13, [leaf, ca(middle, issuer, critical=False)], [root], 0)
    yield vector("malformed extra peer", V12, [direct, b"\x30\x00"], [root], 0)
    yield vector("alternative trust", V13, [leaf, mid], [ca(issuer, issuer, eku=pki.SERVER), root], 2)
    for now, expected in [(int(pki.BEFORE.timestamp()), 2), (int(pki.AFTER.timestamp()), 2),
                          (int(pki.BEFORE.timestamp())-1, 0), (int(pki.AFTER.timestamp())+1, 0)]:
        yield vector(f"inclusive validity {now}", V12, [leaf, mid], [root], expected, now=now)

    # Preserve the signatures on malformed extension encodings. In particular
    # the EKU decoder must keep parsing after finding the required purpose.
    second = x509.UnrecognizedExtension(ObjectIdentifier("1.2.3.4.6"), b"\x05\x00")
    mixed = x509.ExtendedKeyUsage([EKU.CLIENT_AUTH, EKU.SERVER_AUTH])
    cert = client(who, issuer, eku=mixed, extra=[(pki.OPAQUE, False), (second, False)])
    yield vector("valid EKU tail", V13, [cert], [root], 2)
    for label, old, new in [
        ("unterminated EKU", "06082b06010505070301", "06082b06010505070381"),
        ("wrong EKU tag", "06082b06010505070301", "04082b06010505070301"),
        ("duplicate extension", "06042a030406", "06042a030405"),
        ("explicit default false", "0603551d130101ff", "0603551d13010100"),
    ]:
        changed = pki.edited_ed(cert, issuer, bytes.fromhex(old), bytes.fromhex(new))
        yield vector(label, V13, [changed], [root], 0)


def flip(data, index):
    buf = bytearray(data)
    buf[index] ^= 1
    return bytes(buf)


def framing_cases(issuer, who):
    root = ca(issuer, issuer)
    leaf = client(who, issuer)
    for version in (V12, V13):
        chain = [leaf]
        cert = certificate(version, chain)
        at = 7 if version == V12 else 8
        prefix = cert[4:at-3]
        entry = cert[at:]
        for i in range(at+3):
            yield vector(f"corrupt certificate field {i}", version, chain, [root], 0, cert=flip(cert, i))
        for label, payload in [
            ("empty list", b""), ("empty entry", b"\0\0\0" + entry),
            ("truncated DER", entry[:-1]), ("truncated second header", entry + b"\0\0"),
            ("empty second entry", entry + b"\0\0\0"), ("length exceeds list", b"\xff\xff\xff" + entry),
        ]:
            bad = handshake(11, prefix + vec(payload, 3))
            yield vector(label, version, chain, [root], 0, cert=bad)
        yield vector("cross-version framing", version, chain, [root], 0,
                     cert=certificate(V13 if version == V12 else V12, chain))
        yield vector("trailing bytes", version, chain, [root], 0, cert=cert + b"\0")
        yield vector("17 entries", version, [leaf] + [root]*16, [root], 0)
    for label, kwargs in [("nonempty context", dict(ctx=b"challenge")),
                          ("unrequested extension", dict(ext=b"\x00\x12\x00\x00"))]:
        yield vector(label, V13, [leaf], [root], 0, cert=certificate(V13, [leaf], **kwargs))
    for suffix in (b"", b"\0", b"\0\1", b"\1\0"):
        entries = vec(pki.der(leaf), 3) + suffix
        yield vector(f"extension trailer {suffix.hex()}", V13, [leaf], [root], 0,
                     cert=handshake(11, b"\0" + vec(entries, 3)))
    yield vector("unsupported version", 0x0302, [leaf], [root], 0, cert=certificate(V12, [leaf]))

    parent, cas = issuer, []
    for i in range(15):
        node = pki.subject(f"Delegated CA {i}", ed25519.Ed25519PrivateKey.generate())
        cas.append(ca(node, parent))
        parent = node
    chain = [client(who, parent), *reversed(cas)]
    yield vector("16 distinct entries", V13, chain, [root], 2)
    yield vector("unordered issuers", V12, [chain[0], *cas], [root], 2)

    # Keep both the exact-boundary and over-budget certificate signatures
    # valid. A long noncritical value is opaque to this certificate profile.
    def large(size):
        value = x509.UnrecognizedExtension(ObjectIdentifier("1.2.3.4.7"), bytes(size))
        return client(who, issuer, extra=[(value, False)])

    pad = 1 << 19
    pad += (1 << 20) - len(certificate(V13, [large(pad)]))
    for extra in (0, 1):
        item = large(pad + extra)
        assert len(certificate(V13, [item])) == (1 << 20) + extra
        yield vector(f"1 MiB plus {extra}", V13, [item], [root], 0 if extra else 2)


def signatures(kind, key, msg):
    """Generate positive signatures even for disallowed TLS 1.3 combinations."""
    pub = key.public_key()
    if kind == 4:
        sig = key.sign(msg)
        pub.verify(sig, msg)
        yield 0x0807, sig, True
        return
    for i, digest in enumerate(pki.HASHES):
        if kind == 1:
            for scheme, pad, modern in [(0x0401 + 256*i, padding.PKCS1v15(), False),
                                        (0x0804 + i, pki.pss(digest), True)]:
                sig = key.sign(msg, pad, digest)
                pub.verify(sig, msg, pad, digest)
                yield scheme, sig, modern
        else:
            sig = key.sign(msg, ec.ECDSA(digest))
            pub.verify(sig, msg, ec.ECDSA(digest))
            yield 0x0403 + 256*i, sig, kind == (2, 3, 5)[i]


def signature_cases(issuer, keys):
    root = ca(issuer, issuer)
    for kind, who in enumerate(keys, 1):
        leaf = client(who, issuer)
        for version in (V12, V13):
            # Synthetic, binary handshake transcript. The protocol caller
            # supplies the complete unhashed input to CertificateVerify.
            transcript = (handshake(1, bytes(range(64))) + handshake(2, bytes(range(32)))
                          + request(version) + certificate(version, [leaf]))
            msg = transcript + handshake(16, bytes(range(33)))
            if version == V13:
                digest = hashlib.sha384 if kind in (1, 3) else hashlib.sha256
                msg = b" "*64 + b"TLS 1.3, client CertificateVerify\0" + digest(transcript).digest()
            for scheme, sig, modern in signatures(kind, who.key, msg):
                label = f"key {kind}, scheme {scheme:04x}"
                cv = handshake(15, u16(scheme) + vec(sig))
                allowed = version == V12 or modern
                yield vector(label, version, [leaf], [root], kind, msg=msg, cv=cv, valid=allowed)
                if allowed:
                    yield vector(label + " wrong input", version, [leaf], [root], kind, msg=flip(msg, -1), cv=cv)
                    yield vector(label + " wrong signature", version, [leaf], [root], kind, msg=msg, cv=flip(cv, -1))
            if kind == 4:
                for label, bad in [
                    ("unoffered scheme", handshake(15, u16(0x0808) + vec(sig))),
                    ("wrong key family", handshake(15, u16(0x0403) + vec(sig))),
                    ("zero-length signature", handshake(15, u16(scheme) + vec(b""))),
                    ("oversized signature", handshake(15, u16(scheme) + vec(bytes(1025)))),
                    ("truncated signature", handshake(15, u16(scheme) + vec(sig[:-1]))),
                    ("trailing bytes", cv + b"\0"),
                ]:
                    yield vector(label, version, [leaf], [root], kind, cv=bad, msg=msg)
                for i in range(8):
                    yield vector(f"bad CV header {i}", version, [leaf], [root], kind, cv=flip(cv, i), msg=msg)
                if version == V13:
                    yield vector("server context", version, [leaf], [root], kind, cv=cv,
                                 msg=msg.replace(b"client", b"server"))
    # The certificate signature is independent of the leaf's handshake
    # signature. The TLS 1.3 request advertises v1.5 for certificates only.
    for signer in keys:
        if signer is keys[3]:
            continue
        anchor = ca(signer, signer)
        for digest in pki.HASHES:
            for pad in ((None, pki.pss(digest)) if signer is keys[0] else (None,)):
                leaf = client(keys[3], signer, digest=digest, pad=pad)
                yield vector(f"{signer.name} {digest.name} PSS={bool(pad)}", V13, [leaf], [anchor], 4)


def cases(work):
    issuer = pki.subject("Client Root", ed25519.Ed25519PrivateKey.generate())
    middle = pki.subject("Client Issuer", ed25519.Ed25519PrivateKey.generate())
    keys = [pki.subject("RSA client", rsa.generate_private_key(65537, 2048)),
            pki.subject("P-256 client", ec.generate_private_key(ec.SECP256R1())),
            pki.subject("P-384 client", ec.generate_private_key(ec.SECP384R1())),
            pki.subject("Ed25519 client", ed25519.Ed25519PrivateKey.generate()),
            pki.subject("P-521 client", ec.generate_private_key(ec.SECP521R1()))]
    yield from policy_cases(work, issuer, middle, keys[1])
    yield from framing_cases(issuer, keys[1])
    yield from signature_cases(issuer, keys)


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: mtls.py <native-test-binary> [...]")
    with TemporaryDirectory(prefix="tls-mtls-") as tmp:
        fixtures = list(cases(Path(tmp)))
    for arg in sys.argv[1:]:
        binary = Path(arg).resolve()
        for label, payload, expected in fixtures:
            proc = subprocess.run([binary], env={"PATH": ""}, input=payload, capture_output=True, timeout=30)
            if proc.returncode or proc.stdout != expected:
                raise AssertionError(f"{arg} {label}: exit {proc.returncode}, expected {expected.hex()}, "
                                     f"got {proc.stdout.hex()} {proc.stderr!r}")
        print(f"{arg} passed {len(fixtures)} native mTLS cases")


if __name__ == "__main__":
    main()
