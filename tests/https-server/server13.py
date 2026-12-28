"""OpenSSL MemoryBIO client for the native TLS 1.3 server. No sockets."""
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

# Run each profile in a fresh interpreter. OpenSSL reads its suite, group
# and signature preferences only once when the ssl module is initialized.
PROFILES = [
    # suite, group, server scheme, client key (or cache), ALPN, compatibility SID
    (0x1301, 29, 0x0804, "cache", 2, True),
    (0x1302, 23, 0x0805, "cache", 1, True),
    (0x1303, 29, 0x0806, "ed25519", 0, False),
    (0x1302, 29, 0x0807, "rsa", 2, True),
    (0x1303, 23, 0x0403, "cache", 2, False),
    (0x1301, 23, 0x0807, "p256", 1, False),
]
SUITES = {0x1301: "TLS_AES_128_GCM_SHA256", 0x1302: "TLS_AES_256_GCM_SHA384",
          0x1303: "TLS_CHACHA20_POLY1305_SHA256"}
GROUPS = {23: "P-256", 29: "X25519"}
PROTOCOLS = [None, "http/1.1", "h2"]


def frame(data):
    return struct.pack(">I", len(data)) + data


def send(proc, data):
    proc.stdin.write(frame(data))
    proc.stdin.flush()


def receive(proc):
    header = proc.stdout.read(4)
    if len(header) != 4:
        raise AssertionError(f"short frame, peer exit {proc.wait(timeout=3)}")
    n, = struct.unpack(">I", header)
    if n > 270336:
        raise AssertionError("oversized output")
    data = proc.stdout.read(n)
    if len(data) != n:
        raise AssertionError("truncated output")
    return data


def credentials(kind, client=False, issuer=None, large=False):
    from datetime import datetime, timedelta, timezone
    from ipaddress import ip_address
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.asymmetric import ec, ed25519, rsa

    if kind == "rsa":
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    elif kind == "ed25519":
        key = ed25519.Ed25519PrivateKey.generate()
    else:
        key = ec.generate_private_key(ec.SECP256R1())
    ca = issuer is None
    label = "Test Root" if ca else "Test Client" if client else "localhost"
    name = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, label)])
    signer = key if ca else issuer[1]
    now = datetime.now(timezone.utc)
    cert = (x509.CertificateBuilder().subject_name(name).public_key(key.public_key())
            .serial_number(x509.random_serial_number()).not_valid_before(now - timedelta(days=1))
            .not_valid_after(now + timedelta(days=1))
            .issuer_name(name if ca else issuer[0].subject)
            .add_extension(x509.BasicConstraints(ca, 0 if ca else None), critical=True)
            .add_extension(x509.KeyUsage(not ca, False, False, False, False, ca, ca, False, False),
                           critical=True)
            .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
            .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(signer.public_key()),
                           critical=False))
    if not ca:
        purpose = x509.ExtendedKeyUsageOID
        cert = cert.add_extension(x509.ExtendedKeyUsage(
            [purpose.CLIENT_AUTH if client else purpose.SERVER_AUTH]), critical=False)
    if not ca and not client:
        cert = cert.add_extension(x509.SubjectAlternativeName(
            [x509.DNSName("localhost"), x509.IPAddress(ip_address("127.0.0.1"))]), critical=False)
    if large:
        # Force the Certificate message through three encrypted records.
        cert = cert.add_extension(x509.UnrecognizedExtension(
            x509.ObjectIdentifier("1.2.3.4.5.6.7.8"), bytes(33000)), critical=False)
    return cert.sign(signer, hashes.SHA256()), key


def exchange(proc, ctx, profile, events, session, expect_resume, reject):
    import ssl

    suite, group, scheme, mode, alpn, compat = profile
    cache = mode == "cache"
    incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
    hostname = "localhost" if compat else "127.0.0.1"
    events.clear()
    client = ctx.wrap_bio(incoming, outgoing, server_hostname=hostname, session=session)
    try:
        client.do_handshake()
    except ssl.SSLWantReadError:
        pass
    send(proc, outgoing.read())
    incoming.write(receive(proc))
    client.do_handshake()
    assert client.version() == "TLSv1.3" and client.cipher()[0] == SUITES[suite]
    assert client.selected_alpn_protocol() == PROTOCOLS[alpn]
    assert client.session_reused == expect_resume
    expected = [2, 8] + ([] if cache else [13]) + ([] if expect_resume else [11, 15]) + [20]
    assert [t for t, _ in events] == expected, events
    if not expect_resume:
        assert int.from_bytes(events[-2][1][4:6], "big") == scheme
    send(proc, outgoing.read())
    if reject:
        return None

    info = receive(proc)
    assert info[:9] == struct.pack(">HHHBBB", suite, group, scheme, alpn, expect_resume,
                                  32 if compat else 0), info
    assert info[9:] == ctx.expected_fingerprint
    ticket, update, challenge = receive(proc), receive(proc), receive(proc)
    assert bool(ticket) == cache
    incoming.write(ticket + update + challenge)
    assert client.read(16) == b"hello"
    assert [t for t, _ in events[len(expected):]] == ([4, 24] if cache else [24])
    assert events[-1][1] == bytes.fromhex("1800000101")
    assert client.session.has_ticket == cache
    saved = client.session
    payload = b"native\x00TLS 1.3" + bytes(range(256))
    assert client.write(payload) == len(payload)
    send(proc, outgoing.read())
    incoming.write(receive(proc))
    assert client.read(16384) == payload
    try:
        client.unwrap()
    except ssl.SSLWantReadError:
        pass
    send(proc, outgoing.read())
    incoming.write(receive(proc))
    client.unwrap()
    return saved


def check(index, binaries, directory):
    import ssl
    import time
    from cryptography.hazmat.primitives import serialization as ser

    profile = PROFILES[index]
    suite, group, scheme, mode, alpn, compat = profile
    cache = mode == "cache"
    pem, der = ser.Encoding.PEM, ser.Encoding.DER
    root = credentials("p256")
    server_kind = {0x0403: "p256", 0x0807: "ed25519"}.get(scheme, "rsa")
    leaf, key = credentials(server_kind, issuer=root, large=index == 4)
    identity = frame(leaf.public_bytes(der)) + frame(key.private_bytes(
        der, ser.PrivateFormat.PKCS8, ser.NoEncryption()))
    cases = ["accept"]
    if index == 3:
        cases += ["missing", "untrusted"]

    for case in cases:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.minimum_version = ctx.maximum_version = ssl.TLSVersion.TLSv1_3
        ctx.load_verify_locations(cadata=root[0].public_bytes(pem).decode())
        ctx.expected_fingerprint = b""
        if alpn:
            ctx.set_alpn_protocols(PROTOCOLS[1:] if alpn == 2 else ["http/1.1"])
        if not compat:
            ctx.options &= ~ssl.OP_ENABLE_MIDDLEBOX_COMPAT
        if not cache and case != "missing":
            cert, key = credentials(mode, client=True, issuer=root)
            public, private = directory / "client.pem", directory / "client.key"
            public.write_bytes(cert.public_bytes(pem))
            private.write_bytes(key.private_bytes(pem, ser.PrivateFormat.PKCS8, ser.NoEncryption()))
            ctx.load_cert_chain(public, private)
            ctx.expected_fingerprint = hashlib.sha256(cert.public_bytes(der)).digest()
        events = []

        def observe(conn, direction, version, content_type, message_type, data):
            if direction == "read" and content_type == 22:
                events.append((int(message_type), bytes(data)))

        ctx._msg_callback = observe
        start = struct.pack(">QBB", int(time.time()), 1 if cache else 2, 2 if cache else 1)
        start += identity
        if not cache:
            trust = credentials("p256") if case == "untrusted" else root
            start += frame(trust[0].public_bytes(der))
        reject = case != "accept"
        for binary in binaries:
            with subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, env={"PATH": ""}) as proc:
                try:
                    proc.stdin.write(start)
                    session = exchange(proc, ctx, profile, events, None, False, reject)
                    if cache:
                        exchange(proc, ctx, profile, events, session, True, False)
                    data, err = proc.communicate(timeout=10)
                    assert proc.returncode == (17 if reject else 0) and not data and not err, (
                        binary, proc.returncode, data, err)
                finally:
                    if proc.poll() is None:
                        proc.kill()
                        proc.communicate()
        print(f"TLS 1.3 {SUITES[suite]} {GROUPS[group]} {scheme:#06x} {mode} {case} "
              f"({len(binaries)} peers)")


def main(binaries):
    if not binaries:
        raise SystemExit("usage: server13.py PEER [PEER ...]")
    with tempfile.TemporaryDirectory(prefix="tls13-server-") as tmp:
        path = Path(tmp)
        config = path / "openssl.cnf"
        for index, (suite, group, scheme, *_) in enumerate(PROFILES):
            bits = {0x0804: 256, 0x0805: 384, 0x0806: 512}.get(scheme, 256)
            config.write_text("openssl_conf = init\n[init]\nssl_conf = ssl\n"
                              "[ssl]\nsystem_default = options\n[options]\n"
                              f"Ciphersuites = {SUITES[suite]}\nGroups = {GROUPS[group]}\n"
                              f"SignatureAlgorithms = rsa_pss_rsae_sha{bits}:"
                              "ecdsa_secp256r1_sha256:ed25519\n")
            subprocess.run([sys.executable, "-B", __file__, "--profile", str(index),
                            str(path), *binaries], check=True, timeout=60,
                           env={**os.environ, "OPENSSL_CONF": str(config)})


if __name__ == "__main__":
    if sys.argv[1:2] == ["--profile"]:
        check(int(sys.argv[2]), sys.argv[4:], Path(sys.argv[3]))
    else:
        main(sys.argv[1:])
