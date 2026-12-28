"""TLS 1.2 reference bytes and signed handshakes over private pipes.

Run without arguments for the fixed fixtures or pass v12.flex binaries to
also exercise independent ECDHE, signature, transcript and record processing.
"""
import hashlib
import hmac
import os
import select
import struct
import subprocess
import sys
import time
from pathlib import Path

from cryptography.hazmat.primitives import hashes, serialization as ser
from cryptography.hazmat.primitives.asymmetric import ec, padding, x25519
from cryptography.hazmat.primitives.ciphers.aead import AESGCM, ChaCha20Poly1305


ROOT = Path(__file__).resolve().parents[2]
AES128 = (0xC02B, 0xC02F)
AES256 = (0xC02C, 0xC030)
CHACHA = (0xCCA8, 0xCCA9)
CCS = b"\x14\x03\x03\x00\x01\x01"
ALERT = b"\x01\x00"


def header(kind, size):
    return struct.pack(">BHH", kind, 0x0303, size)


def handshake(kind, body):
    return bytes([kind]) + len(body).to_bytes(3, "big") + body


def prf(digest, key, label, seed, size):
    def mac(data):
        return hmac.digest(key, data, digest)

    a = label + seed
    result = b""
    while len(result) < size:
        a = mac(a)
        result += mac(a + label + seed)
    return result[:size]


class Traffic:
    def __init__(self, key, iv):
        self.iv = iv
        self.cipher = AESGCM(key) if len(iv) == 4 else ChaCha20Poly1305(key)

    def seal(self, seq, kind, data, server):
        aad = seq.to_bytes(8, "big") + header(kind, len(data))
        if len(self.iv) == 4:
            # RFC 5288 allows arbitrary unique explicit values. Deliberately
            # use a server nonce unrelated to the GCM sequence encoding.
            explicit = (seq + (0x8796A5B4C3D2E1F0 if server else 0)).to_bytes(8, "big")
            nonce = self.iv + explicit
        else:
            explicit = b""
            nonce = (int.from_bytes(self.iv, "big") ^ seq).to_bytes(12, "big")
        body = explicit + self.cipher.encrypt(nonce, data, aad)
        return header(kind, len(body)) + body


def derive(suite, transcript, client, server, shared):
    digest = hashlib.sha384 if suite in AES256 else hashlib.sha256
    keysize = 16 if suite in AES128 else 32
    ivsize = 12 if suite in CHACHA else 4
    seed = digest(transcript).digest()
    master = prf(digest, shared, b"extended master secret", seed, 48)
    material = prf(digest, master, b"key expansion", server + client, 2 * (keysize + ivsize))
    keys, ivs = material[:2 * keysize], material[2 * keysize:]
    tx = Traffic(keys[:keysize], ivs[:ivsize])
    rx = Traffic(keys[keysize:], ivs[ivsize:])
    cf = handshake(20, prf(digest, master, b"client finished", seed, 12))
    sf = handshake(20, prf(digest, master, b"server finished", digest(transcript + cf).digest(), 12))
    return master, tx, rx, cf, sf


def vector(suite):
    transcript = bytes(range(256)) + bytes(range(3))
    master, tx, rx, cf, sf = derive(suite, transcript, transcript[:32],
                                     transcript[32:64], transcript[64:96])
    message = b"\x00TLS 1.2\xff"
    flight = (CCS + rx.seal(0, 22, sf[:2], True) + rx.seal(1, 22, sf[2:], True)
              + rx.seal(2, 23, b"", True) + rx.seal(3, 23, message, True)
              + rx.seal(4, 21, ALERT, True))
    return (master, tx.seal(0, 22, cf, False), flight,
            tx.seal(1, 23, message, False), tx.seal(2, 21, ALERT, False))


def check_vectors():
    source = (ROOT / "libs/tls/tests/v12.flex").read_text()
    for suite in (0xC02B, 0xC030, 0xCCA8):
        for value in vector(suite):
            if f'"{value.hex()}"' not in source:
                raise ValueError(f"{suite:04x} missing expected fixture {value.hex()}")
    print("TLS 1.2 independent reference vectors match")


def opaque(data, n=2):
    return len(data).to_bytes(n, "big") + data


def extension(kind, data):
    return kind.to_bytes(2, "big") + opaque(data)


def plain_record(data):
    return header(22, len(data)) + data


def send_receive(proc, data):
    proc.stdin.write(opaque(data, 4))
    proc.stdin.flush()

    def read_exact(n):
        buf = b""
        while len(buf) != n:
            if not select.select([proc.stdout], [], [], 10)[0]:
                raise TimeoutError("no response from Flexscript")
            part = os.read(proc.stdout.fileno(), n - len(buf))
            if not part:
                raise ValueError(f"short adapter response, exit {proc.wait(timeout=2)}")
            buf += part
        return buf

    size = int.from_bytes(read_exact(4), "big")
    assert 0 < size <= 65536
    return read_exact(size)


def sign(signer, scheme, message):
    if scheme == 0x0807:
        return signer.sign(message)
    bits = scheme & 255 if scheme >> 8 == 8 else scheme >> 8
    digest = {4: hashes.SHA256, 5: hashes.SHA384, 6: hashes.SHA512}[bits]()
    if scheme & 255 == 3:
        return signer.sign(message, ec.ECDSA(digest))
    mode = padding.PKCS1v15()
    if scheme >> 8 == 8:
        mode = padding.PSS(mgf=padding.MGF1(digest), salt_length=digest.digest_size)
    return signer.sign(message, mode, digest)


def fresh_key(group):
    if group == 29:
        key = x25519.X25519PrivateKey.generate()
        return key, key.public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw)
    key = ec.generate_private_key(ec.SECP256R1())
    return key, key.public_key().public_bytes(ser.Encoding.X962, ser.PublicFormat.UncompressedPoint)


def server_flight(ch, root, leaf, signer, group, scheme, suite, request, case):
    assert ch == handshake(1, ch[4:]) and ch[4:6] == b"\x03\x03" and ch[38] == 32
    random = os.urandom(32)
    if case in ("sentinel0", "sentinel1"):
        random = random[:24] + b"DOWNGRD" + bytes([int(case[-1])])
    extensions = extension(0xFF01, b"\0") + extension(0, b"")
    if case != "no-ems":
        extensions += extension(23, b"")
    extensions += extension(11, b"\3\0\1\2")
    alpn = 2 if group == 29 else 1
    protocol = b"h2" if alpn == 2 else b"http/1.1"
    extensions += extension(16, opaque(opaque(protocol, 1)))
    sid = bytes(c ^ 255 for c in ch[39:71]) if request else b""
    sh = handshake(2, b"\x03\x03" + random + opaque(sid, 1) +
                   struct.pack(">HB", suite, 0) + opaque(extensions))
    cert = handshake(11, opaque(opaque(leaf.public_bytes(ser.Encoding.DER), 3), 3))

    private, point = fresh_key(group)
    if case == "invalid-share":
        point = bytes(32) if group == 29 else b"\x04" + bytes(64)
    params = struct.pack(">BH", 3, group) + opaque(point, 1)
    signature = sign(signer, scheme, ch[6:38] + random + params)
    if case == "signature":
        signature = bytes([signature[0] ^ 1]) + signature[1:]
    ske = handshake(12, params + scheme.to_bytes(2, "big") + opaque(signature))
    cr = b""
    if request:
        names = opaque(root.subject.public_bytes())
        cr = handshake(13, b"\x02\x01\x40" + opaque(b"\x04\x03\x08\x04") + opaque(names))
    rest = cert + ske + cr + handshake(14, b"")
    # HelloRequest during a full handshake is ignored. The client's
    # Finished must still cover every other message, including the request
    # for a certificate, exactly once.
    messages = sh + (handshake(0, b"") if request else b"") + rest
    # Split the first and last handshake headers across records. Place
    # Certificate, ServerKeyExchange and the optional request together.
    parts = (messages[:1], messages[1:21], messages[21:-2], messages[-2:])
    return private, random, alpn, ch + sh + rest, b"".join(map(plain_record, parts))


def client_flight(wire, group, request, private):
    if request:
        empty = plain_record(handshake(11, bytes(3)))
        assert wire.startswith(empty)
        wire = wire[len(empty):]
    key_size = 32 if group == 29 else 65
    point = wire[10:10 + key_size]
    cke = handshake(16, opaque(point, 1))
    expect = plain_record(cke) + CCS
    assert wire.startswith(expect) and len(point) == key_size
    if group == 29:
        shared = private.exchange(x25519.X25519PublicKey.from_public_bytes(point))
    else:
        assert point[0] == 4
        shared = private.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(
            ec.SECP256R1(), point))
    return shared, (handshake(11, bytes(3)) if request else b"") + cke, wire[len(expect):]


def exchange(proc, root, leaf, signer, group, scheme, suite, request, case):
    ch = send_receive(proc, int(time.time()).to_bytes(8, "big") + root.public_bytes(ser.Encoding.DER))
    private, random, alpn, transcript, wire = server_flight(
        ch, root, leaf, signer, group, scheme, suite, request, case)
    if case in ("sentinel0", "sentinel1", "no-ems", "signature", "invalid-share", "wrong-suite"):
        out, err = proc.communicate(opaque(wire, 4), timeout=10)
        assert (proc.returncode, out, err) == (20, b"", b""), (proc.returncode, out, err)
        return
    flight = send_receive(proc, wire)
    shared, messages, finished = client_flight(flight, group, request, private)
    _, tx, rx, cf, sf = derive(suite, transcript + messages, ch[6:38], random, shared)
    assert finished == tx.seal(0, 22, cf, False), "Client Finished or EMS transcript mismatch"
    if case == "verify-data":
        sf = sf[:-1] + bytes([sf[-1] ^ 1])
    payload = bytes(range(256)) * (64 if request else 3)
    records = [(22, sf[:1]), (22, sf[1:4]), (22, sf[4:]),
               (22, bytes(2)), (22, bytes(2)),  # fragmented, ignored HelloRequest
               (23, b""), (23, payload), (21, ALERT)]
    if case == "before-finished":
        records.insert(1, (23, b"early"))
    if case == "fatal-close":
        records[-1] = (21, b"\x02\0")
    wire = CCS + b"".join(rx.seal(seq, kind, data, True)
                          for seq, (kind, data) in enumerate(records))
    if case == "tag":
        wire = wire[:-1] + bytes([wire[-1] ^ 1])
    out, err = proc.communicate(opaque(wire, 4), timeout=10)
    if case:
        assert (proc.returncode, out, err) == (21, b"", b""), (proc.returncode, len(out), err)
    else:
        expected = struct.pack(">HB", suite, alpn) + tx.seal(1, 23, payload, False)
        expected += tx.seal(2, 21, ALERT, False)
        assert (proc.returncode, out, err) == (0, opaque(expected, 4), b""), (
            proc.returncode, len(out), err)


def check_peers(binaries):
    from peers import certificate, client, key
    ca = key("p256")
    root = certificate("TLS 1.2 tests", ca.public_key(), None, ca, depth=0)
    keys = {kind: key(kind) for kind in ("rsa", "p256", "p384", "p521", "ed25519")}
    leaves = {kind: certificate("loopback", priv.public_key(), root, ca)
              for kind, priv in keys.items()}
    rsa = (0xC02F, 0xC030, 0xCCA8)
    ec_suites = (0xC02B, 0xC02C, 0xCCA9)
    cases = []
    for kind, schemes, suites in (
        ("rsa", (0x0401, 0x0501, 0x0601, 0x0804, 0x0805, 0x0806), rsa),
        ("p256", (0x0403, 0x0503, 0x0603), ec_suites),
        ("p384", (0x0403, 0x0503, 0x0603), ec_suites),
        ("p521", (0x0403, 0x0503, 0x0603), ec_suites),
        ("ed25519", (0x0807,), ec_suites),
    ):
        for i, scheme in enumerate(schemes):
            for group in (29, 23):
                cases.append((kind, group, scheme, suites[i % 3], (group == 23) ^ bool(i & 1), ""))
    for case in ("sentinel0", "sentinel1", "no-ems", "signature", "invalid-share", "wrong-suite",
                 "verify-data", "before-finished", "fatal-close", "tag"):
        suite = 0xC02F if case == "wrong-suite" else 0xCCA9
        cases.append(("ed25519", 29, 0x0807, suite, False, case))
    cases.append(("rsa", 23, 0x0804, 0xC030, True, "invalid-share"))
    for binary in binaries:
        for kind, group, scheme, suite, request, case in cases:
            try:
                with client(binary, stdin=subprocess.PIPE) as proc:
                    exchange(proc, root, leaves[kind], keys[kind], group, scheme, suite, request, case)
            except Exception:
                print("TLS 1.2 fixture failed", binary, kind, group, hex(scheme), hex(suite),
                      request, case, file=sys.stderr)
                raise
        print(f"{Path(binary).name} passed {len(cases)} independent TLS 1.2 peer checks")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Run these tests with Python assertions enabled")
    check_vectors()
    if sys.argv[1:]:
        check_peers(sys.argv[1:])
