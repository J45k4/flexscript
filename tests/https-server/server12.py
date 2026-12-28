"""Independent TLS 1.2 client and OpenSSL MemoryBIO checks over private pipes."""
from contextlib import contextmanager
import datetime as dt
import hashlib
import os
from pathlib import Path
import ssl
import struct
import subprocess
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization as ser
from cryptography.hazmat.primitives.asymmetric import ec, padding, x25519

# Test-only primitives shared with the independent native-client fixtures.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "https"))
from peers import client, key
from v12 import (AES128, AES256, ALERT, CCS, CHACHA, Traffic, extension, fresh_key,
                 handshake, opaque, plain_record, prf, send_receive, sign)
import verify as pki


RSA = (0xC02F, 0xC030, 0xCCA8)
ECDSA = (0xC02B, 0xC02C, 0xCCA9)
REQUEST = bytes.fromhex("0d00001b020140001404030503060308070804080508060401050106010000")
PROTOCOLS = [b"", b"http/1.1", b"h2"]
FAIL = b"\xff"


def u16(n):
    return n.to_bytes(2, "big")


def flip(data):
    return data[:-1] + bytes([data[-1] ^ 1])


def cert_message(chain):
    return handshake(11, opaque(b"".join(opaque(pki.der(cert), 3) for cert in chain), 3))


def fixtures():
    ca = pki.subject("TLS 1.2 test CA", key("p256"))
    start = dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=1)
    window = {"before": min(start, pki.BEFORE),
              "after": max(start + dt.timedelta(days=3), pki.AFTER)}
    root = pki.issue(ca, ca, ca=True, depth=0, **window)
    servers, clients = {}, {}
    for kind in ("rsa", "ed25519", "p256", "large"):
        priv = key("p256" if kind == "large" else kind)
        extra = []
        if kind == "large":
            extra = [(x509.UnrecognizedExtension(x509.ObjectIdentifier("1.2.3.4.5"),
                                                 bytes(33000)), False)]
        leaf = pki.issue(pki.subject("Test server", priv), ca, extra=extra, **window)
        servers[kind] = ([leaf, root], priv)
        who = pki.subject("Test client", priv)
        clients[kind] = (pki.issue(who, ca, names=None, eku=pki.CLIENT, **window), priv)
    return root, servers, clients


@contextmanager
def adapter(binary, identity, count, cache=False, trust=None, high=True):
    chain, private = identity
    mode = 2 if trust else int(cache)
    cert = b"".join(c.public_bytes(ser.Encoding.PEM) for c in chain)
    secret = private.private_bytes(ser.Encoding.DER, ser.PrivateFormat.PKCS8, ser.NoEncryption())
    setup = struct.pack(">QBBB", pki.NOW, mode, count, high)
    setup += opaque(cert, 4) + opaque(secret, 4)
    if trust:
        setup += opaque(pki.der(trust), 4)
    with client(binary, stdin=subprocess.PIPE) as proc:
        proc.stdin.write(setup)
        yield proc
        out, err = proc.communicate(timeout=10)
        assert (proc.returncode, out, err) == (0, b"", b""), (proc.returncode, out, err)


def hello(suite, group, scheme, alpn, host, sid):
    # Exercise both RFC 5746 signalling options and omission of optional
    # extensions. Put only the requested group and scheme on the wire.
    suites = u16(suite) + (u16(255) if group == 29 else b"")
    ext = extension(23, b"") + extension(10, opaque(u16(group)))
    ext += extension(13, opaque(u16(scheme)))
    if group == 23:
        ext += extension(0xFF01, b"\0") + extension(11, b"\x01\0")
    if host:
        ext += extension(0, opaque(b"\0" + opaque(host)))
    if alpn:
        ext += extension(16, opaque(b"".join(opaque(p, 1) for p in PROTOCOLS[1:alpn+1])))
    return handshake(1, b"\x03\x03" + os.urandom(32) + opaque(sid, 1) +
                     opaque(suites) + b"\x01\0" + opaque(ext))


def parse_flight(wire):
    raw = b""
    while wire[:1] == b"\x16":
        n = int.from_bytes(wire[3:5], "big")
        assert wire[1:3] == b"\x03\x03" and 1 <= n <= 16384 and n <= len(wire) - 5
        raw += wire[5:5+n]
        wire = wire[5+n:]
    messages = []
    while raw:
        n = int.from_bytes(raw[1:4], "big") + 4
        assert n <= len(raw)
        messages.append(raw[:n])
        raw = raw[n:]
    return messages, wire


def check_signature(public, scheme, sig, message):
    if scheme == 0x0807:
        public.verify(sig, message)
    elif scheme == 0x0403:
        public.verify(sig, message, ec.ECDSA(hashes.SHA256()))
    else:
        bits = scheme & 255 if scheme >> 8 == 8 else scheme >> 8
        digest = {4: hashes.SHA256, 5: hashes.SHA384, 6: hashes.SHA512}[bits]()
        method = pki.pss(digest) if scheme >> 8 == 8 else padding.PKCS1v15()
        public.verify(sig, message, method, digest)


def ecdhe(identity, ske, group, scheme, randoms):
    private, pub = fresh_key(group)
    peer = ske[8:8+len(pub)]
    params = b"\x03" + u16(group) + opaque(peer, 1)
    signature = ske[12+len(pub):]
    assert ske == handshake(12, params + u16(scheme) + opaque(signature))
    check_signature(identity[0][0].public_key(), scheme, signature, randoms + params)
    if group == 29:
        shared = private.exchange(x25519.X25519PublicKey.from_public_bytes(peer))
    else:
        shared = private.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(
            ec.SECP256R1(), peer))
    return pub, shared


def traffic(suite, digest, master, seed):
    k = 16 if suite in AES128 else 32
    v = 12 if suite in CHACHA else 4
    block = prf(digest, master, b"key expansion", seed, 2 * (k + v))
    return Traffic(block[:k], block[2*k:2*k+v]), Traffic(block[k:2*k], block[-v:])


def finished(digest, master, transcript, server=False):
    label = b"server finished" if server else b"client finished"
    return handshake(20, prf(digest, master, label, digest(transcript).digest(), 12))


def exchange(proc, identity, suite, group, scheme, alpn, *, host=pki.HOST,
             cache=False, offer=b"", resume=None, auth=None, high=True, case=""):
    ch = hello(suite, group, scheme, alpn, host, offer)
    response = send_receive(proc, ch)
    assert response[:1] == b"\0"
    messages, protected = parse_flight(response[1:])
    sh = messages[0]
    random = sh[6:38]
    assert random.endswith(b"DOWNGRD\x01") == high
    sid = sh[39:39+sh[38]]
    assert len(sid) == (32 if cache else 0)
    if resume:
        assert sid == offer and len(messages) == 1
    elif cache:
        assert sid != offer
    ext = extension(0xFF01, b"\0") + extension(23, b"")
    if host and not resume:
        ext += extension(0, b"")
    if group == 23 and not resume:
        ext += extension(11, b"\x01\0")
    if alpn:
        ext += extension(16, opaque(opaque(PROTOCOLS[alpn], 1)))
    assert sh == handshake(2, b"\x03\x03" + random + opaque(sid, 1) + u16(suite) + b"\0" + opaque(ext))
    transcript = ch + b"".join(messages)
    digest = hashlib.sha384 if suite in AES256 else hashlib.sha256
    fingerprint = b""
    if resume:
        master = resume
    else:
        assert not protected and messages[1] == cert_message(identity[0])
        assert messages[3:] == ([REQUEST] if auth else []) + [handshake(14, b"")]
        pub, shared = ecdhe(identity, messages[2], group, scheme, ch[6:38] + random)
        if case == "bad-point":
            pub = (b"\x04" + bytes(64)) if group == 23 else bytes(32)
        if case == "bad-encoding":
            pub = b"\x02" + pub[1:]
        cke = handshake(16, opaque(pub, 1))
        client_messages = cke
        if auth:
            (cert, signing), client_scheme = auth
            fingerprint = hashlib.sha256(pki.der(cert)).digest()
            client_messages = cert_message([cert]) + cke
        transcript += client_messages
        master = prf(digest, shared, b"extended master secret", digest(transcript).digest(), 48)
        if auth:
            signed = transcript[:-1] if case == "wrong-transcript" else transcript
            cv = handshake(15, u16(client_scheme) + opaque(sign(signing, client_scheme, signed)))
            client_messages += cv
            transcript += cv
        if case == "missing-cert":
            client_messages = cke
        if case == "empty-cert":
            client_messages = cert_message([]) + cke
        if case == "missing-verify":
            client_messages = client_messages[:-len(cv)]
        if case == "trailing-byte":
            client_messages += b"\0"
        # Split a header, coalesce the remaining messages and divide the
        # final body again. Only the four-byte handshake headers are hashed.
        parts = (client_messages[:1], client_messages[1:3], client_messages[3:-1],
                 client_messages[-1:])
        wire = b"".join(map(plain_record, parts))
        if case == "missing-verify":
            wire += CCS
        reply = send_receive(proc, wire)
        if case in ("bad-point", "bad-encoding", "missing-cert", "empty-cert", "missing-verify",
                    "wrong-transcript", "wrong-purpose", "trailing-byte"):
            assert reply == FAIL, case
            return sid, master
        assert reply == b"\0", "client proof or application state published before Finished"

    tx, rx = traffic(suite, digest, master, random + ch[6:38])
    if resume:
        sf = finished(digest, master, transcript, True)
        assert protected == CCS + rx.seal(0, 22, sf, False)
        transcript += sf
    cf = finished(digest, master, transcript)
    if case == "wrong-finished":
        cf = flip(cf)
    # Use arbitrary explicit GCM nonces in the client direction. The
    # server direction uses the sequence number, including for Finished.
    first = CCS + tx.seal(0, 22, cf[:2], True)
    if case == "bad-ccs":
        assert send_receive(proc, flip(CCS)) == FAIL
        return sid, master
    assert send_receive(proc, first) == b"\0"
    second = tx.seal(1, 22, cf[2:], True)
    if case == "truncated":
        assert send_receive(proc, second[:-1]) == b"\0" and send_receive(proc, b"") == FAIL
        return sid, master
    if case == "early":
        second = tx.seal(1, 23, b"early", True)
    if case == "bad-tag":
        second = flip(second)
    reply = send_receive(proc, second)
    if case in ("wrong-finished", "early", "bad-tag"):
        assert reply == FAIL, case
        return sid, master
    flags = 1 + 2 * bool(resume) + 8 * bool(auth)
    expected = bytes([flags]) + fingerprint
    if not resume:
        sf = finished(digest, master, transcript + cf, True)
        expected += CCS + rx.seal(0, 22, sf, False)
    assert reply == expected, "Finished, master secret, or authentication metadata mismatch"

    payload = bytes(range(256)) * 64
    data = tx.seal(3, 23, payload, True)
    close = tx.seal(4, 21, ALERT, True)
    if case == "replay":
        close = data
    if case == "fatal-close":
        close = tx.seal(4, 21, b"\x02\0", True)
    if case == "renegotiate":
        close = tx.seal(4, 22, ch, True)
    reply = send_receive(proc, tx.seal(2, 23, b"", True) + data + close)
    if case:
        assert reply == FAIL, case
    else:
        expected = bytes([flags + 4]) + fingerprint
        expected += rx.seal(1, 23, payload, False) + rx.seal(2, 21, ALERT, False)
        assert reply == expected, "application echo or close_notify mismatch"
    return sid, master


def openssl_exchange(proc, ctx, session=None):
    """Also exercise an independent TLS stack using its actual wire format."""
    incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
    peer = ctx.wrap_bio(incoming, outgoing, server_hostname=pki.HOST.decode(), session=session)
    try:
        peer.do_handshake()
    except ssl.SSLWantReadError:
        pass
    hello_record = outgoing.read()
    assert hello_record[0] == 22 and len(hello_record) == 5 + int.from_bytes(hello_record[3:5], "big")
    response = send_receive(proc, hello_record[5:])
    assert response[:1] == b"\0"
    incoming.write(response[1:])
    try:
        peer.do_handshake()
        assert session is not None
    except ssl.SSLWantReadError:
        assert session is None
    response = send_receive(proc, outgoing.read())
    flags = 3 if session else 1
    assert response[0] == flags
    if session:
        assert len(response) == 1
    else:
        incoming.write(response[1:])
        peer.do_handshake()
    assert peer.version() == "TLSv1.2" and peer.session_reused == bool(session)
    assert peer.selected_alpn_protocol() == "h2"
    saved = peer.session
    assert len(saved.id) == 32 and not saved.has_ticket
    payload = b"OpenSSL\0MemoryBIO\xff"
    assert peer.write(payload) == len(payload)
    reply = send_receive(proc, outgoing.read())
    assert reply[0] == flags
    incoming.write(reply[1:])
    assert peer.read(len(payload)) == payload
    try:
        peer.unwrap()
    except ssl.SSLWantReadError:
        pass
    reply = send_receive(proc, outgoing.read())
    assert reply[0] == flags + 4
    incoming.write(reply[1:])
    peer.unwrap()
    return saved


def openssl(binary, root, servers):
    for kind, cipher, group in (("rsa", "ECDHE-RSA-AES128-GCM-SHA256", "X25519"),
                                ("p256", "ECDHE-ECDSA-CHACHA20-POLY1305", "prime256v1")):
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.minimum_version = ctx.maximum_version = ssl.TLSVersion.TLSv1_2
        ctx.options |= ssl.OP_NO_TICKET
        ctx.set_ciphers(cipher)
        ctx.set_ecdh_curve(group)
        ctx.load_verify_locations(cadata=root.public_bytes(ser.Encoding.PEM).decode())
        ctx.set_alpn_protocols(["http/1.1", "h2"])
        with adapter(binary, servers[kind], 2, cache=True) as proc:
            session = openssl_exchange(proc, ctx)
            assert openssl_exchange(proc, ctx, session).id == session.id


def check(binary, root, servers, clients):
    count = 0
    # Each RSA signature option appears with both X25519 and P-256.
    # For all six ciphers, check a full exchange and its abbreviated peer.
    profiles = [
        ("rsa", RSA, (0x0401, 0x0501, 0x0601, 0x0804, 0x0805, 0x0806)),
        ("p256", ECDSA, (0x0403,) * 3),
        ("ed25519", ECDSA, (0x0807,) * 3),
    ]
    for kind, suites, schemes in profiles:
        for i, scheme in enumerate(schemes):
            for group in (29, 23):
                identity = servers[kind]
                args = identity, suites[i % 3], group, scheme, i % 3
                with adapter(binary, identity, 2, cache=True) as proc:
                    sid, master = exchange(proc, *args, cache=True)
                    exchange(proc, *args, cache=True, offer=sid, resume=master)
                    count += 2
    with adapter(binary, servers["large"], 1, high=False) as proc:
        exchange(proc, servers["large"], 0xC02B, 23, 0x0403, 0, host=b"", high=False)
        count += 1

    identity = servers["p256"]
    # An unverified Finished cannot install a session. A recognized ID
    # with a different SNI, ALPN or cipher must fall back to a full flight.
    with adapter(binary, identity, 7, cache=True) as proc:
        args = identity, 0xC02C, 23, 0x0403, 2
        bad, _ = exchange(proc, *args, cache=True, case="wrong-finished")
        sid, master = exchange(proc, *args, cache=True, offer=bad)
        exchange(proc, *args, cache=True, offer=sid, host=b"other.example.test")
        exchange(proc, identity, 0xC02C, 23, 0x0403, 1, cache=True, offer=sid)
        exchange(proc, identity, 0xC02B, 23, 0x0403, 2, cache=True, offer=sid)
        exchange(proc, *args, cache=True, offer=sid, resume=master, case="wrong-finished")
        exchange(proc, *args, cache=True, offer=sid, resume=master)
        count += 7

    for group, suite, kind, scheme in ((23, 0xC02C, "rsa", 0x0805),
                                       (29, 0xC02B, "rsa", 0x0601),
                                       (29, 0xCCA9, "ed25519", 0x0807),
                                       (23, 0xC02C, "p256", 0x0403)):
        with adapter(binary, identity, 1, trust=root) as proc:
            exchange(proc, identity, suite, group, 0x0403, 2, auth=(clients[kind], scheme))
            count += 1
    for case in ("wrong-transcript", "missing-cert", "empty-cert", "missing-verify",
                 "wrong-purpose", "wrong-finished"):
        auth = clients["p256"]
        if case == "wrong-purpose":
            auth = identity[0][0], identity[1]
        with adapter(binary, identity, 1, trust=root) as proc:
            exchange(proc, identity, 0xC02C, 23, 0x0403, 1, auth=(auth, 0x0403), case=case)
            count += 1
    for case in ("bad-point", "bad-encoding", "trailing-byte", "early", "wrong-finished",
                 "bad-ccs", "bad-tag", "truncated", "replay", "fatal-close", "renegotiate"):
        with adapter(binary, identity, 1) as proc:
            exchange(proc, identity, 0xCCA9, 23, 0x0403, 1, case=case)
            count += 1
    with adapter(binary, identity, 1) as proc:
        exchange(proc, identity, 0xC02B, 29, 0x0403, 0, case="bad-point")
        count += 1
    openssl(binary, root, servers)
    print(f"{Path(binary).name} passed {count} independent TLS 1.2 connections and 4 OpenSSL sessions")


if __name__ == "__main__":
    if not __debug__ or not sys.argv[1:]:
        raise SystemExit("usage: python3 -B server12.py PEER [PEER ...] (assertions required)")
    data = fixtures()
    for executable in sys.argv[1:]:
        check(executable, *data)
