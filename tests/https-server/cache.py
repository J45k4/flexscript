"""Offline server resumption. Run with one or more cache.flex binaries.

Use OpenSSL's TLS client through Python memory BIOs, then independently
encode RFC 8446 offers and derive each ticket PSK and binder with hashlib
and hmac. Nothing connects to a socket or installs the public test CA.
"""
import hashlib
import hmac
import os
import select
import ssl
import struct
import subprocess
import sys
from pathlib import Path


NOW = 1_800_000_000


def check(ok, description):
    if not ok:
        raise AssertionError(description)


def read_exact(pipe, size):
    data = b""
    while len(data) < size:
        check(select.select([pipe], [], [], 15)[0], "peer timed out")
        chunk = os.read(pipe.fileno(), size - len(data))
        check(chunk, "peer closed early")
        data += chunk
    return data


class Peer:
    def __init__(self, process):
        self.process = process
        self.count = 0
        status, self.ca = self.receive()
        check(status == 0 and self.ca, "fixture CA")

    def receive(self):
        pipe = self.process.stdout
        status, size = struct.unpack(">iI", read_exact(pipe, 8))
        check(size <= 65536, "oversize response")
        return status, read_exact(pipe, size)

    def send(self, command, payload=b"", now=NOW):
        self.process.stdin.write(struct.pack(">BII", command, now, len(payload)) + payload)
        self.process.stdin.flush()
        if command:
            return self.receive()

    def expect(self, command, payload, status, result=b"", now=NOW):
        got, data = self.send(command, payload, now)
        check((status, result) == (got, data),
              f"case {self.count} expected status {status}, length {len(result)}, got {got}, {len(data)}")
        self.count += 1


def handshake(peer, context, version, now, session=None, resumed=False):
    incoming = ssl.MemoryBIO()
    outgoing = ssl.MemoryBIO()
    client = context.wrap_bio(incoming, outgoing, server_hostname="server.test", session=session)
    command, status = 4, 0
    complete = False
    for _ in range(10):
        try:
            client.do_handshake()
            complete = True
        except ssl.SSLWantReadError:
            pass
        if outgoing.pending:
            status, records = peer.send(command, outgoing.read(), now)
            command = 5
            check(status >= 0, "server rejected a client handshake flight")
            if records:
                incoming.write(records)
        if complete and status:
            break
    check(complete and status == 1 + resumed and client.session_reused == resumed,
          f"{version.name} client and server resumption at {now}")
    check(client.selected_alpn_protocol() == "h2", "negotiated ALPN")
    # Process the server's post-handshake ticket and authenticate application
    # bytes in both directions before retaining the client's session.
    message = b"offline\0session"
    check(client.write(message) == len(message), "client write")
    status, records = peer.send(5, outgoing.read(), now)
    check(status == 1 + resumed, "server established")
    incoming.write(records)
    check(client.read(len(message)) == message, "authenticated echo")
    saved = client.session
    if version == ssl.TLSVersion.TLSv1_3:
        check(saved.has_ticket and saved.ticket_lifetime_hint == 120, "client accepted ticket")
    else:
        check(not saved.has_ticket and len(saved.id) == 32, "client accepted session ID")
    try:
        client.unwrap()
    except ssl.SSLWantReadError:
        pass
    status, records = peer.send(5, outgoing.read(), now)
    check(status == 1 + resumed and records, "server close_notify")
    incoming.write(records)
    client.unwrap()
    peer.count += 1
    return saved


def openssl(peer):
    for i, version in enumerate((ssl.TLSVersion.TLSv1_2, ssl.TLSVersion.TLSv1_3)):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(cadata=peer.ca)
        context.minimum_version = context.maximum_version = version
        context.set_alpn_protocols(["h2", "http/1.1"])
        now = NOW + 1000 * i
        first = handshake(peer, context, version, now)
        second = handshake(peer, context, version, now + 1, first, True)
        handshake(peer, context, version, now + 2, first, version == ssl.TLSVersion.TLSv1_2)
        handshake(peer, context, version, now + 121, second, False)


def u16(n):
    return struct.pack(">H", n)


def vec8(data):
    return bytes([len(data)]) + data


def vec16(data):
    return u16(len(data)) + data


def ext(kind, data):
    return u16(kind) + vec16(data)


def hello(suite, psk=None, *, modes=b"\1\1", host=b"server.test", alpn=b"h2", extra=b"", tail=b""):
    body = b"\3\3" + bytes(range(32)) + vec8(bytes(range(32, 64))) + vec16(u16(suite)) + b"\1\0"
    extensions = ext(43, vec8(u16(0x0304))) + ext(13, vec16(u16(0x0807)))
    extensions += ext(10, vec16(u16(29))) + ext(51, vec16(u16(29) + vec16(b"\t" + bytes(31))))
    if host:
        extensions += ext(0, vec16(b"\0" + vec16(host)))
    if alpn:
        extensions += ext(16, vec16(vec8(alpn)))
    if modes is not None:
        extensions += ext(45, modes)
    extensions += extra
    if psk is not None:
        extensions += ext(41, psk)
    body += vec16(extensions + tail)
    return b"\1" + len(body).to_bytes(3, "big") + body


# All HKDF outputs have exactly one digest block in this schedule.
def expand(digest, secret, label, context):
    info = u16(digest().digest_size) + vec8(b"tls13 " + label) + vec8(context)
    return hmac.digest(secret, info + b"\1", digest)


class Ticket:
    def __init__(self, peer, suite, now, **options):
        self.suite = suite
        self.digest = hashlib.sha384 if suite == 0x1302 else hashlib.sha256
        self.d = self.digest().digest_size
        master = bytes(range(self.d))
        transcript = self.digest(b"through client Finished").digest()
        status, wire = peer.send(1, master.ljust(48, b"\0") + transcript.ljust(48, b"\0")
                                 + hello(suite, **options), now)
        check(status == len(wire) == 65 and wire[:4] == b"\4\0\0\x3d", "ticket framing")
        lifetime, self.add = struct.unpack(">II", wire[4:12])
        check(lifetime == 120 and wire[12] == 16 and wire[29:31] == u16(32)
              and wire[63:] == b"\0\0", "lifetime, nonce, ticket and empty extensions")
        self.nonce, self.identity = wire[13:29], wire[31:63]
        rms = expand(self.digest, master, b"res master", transcript)
        self.psk = expand(self.digest, rms, b"resumption", self.nonce)
        early = hmac.digest(bytes(self.d), self.psk, self.digest)
        binder = expand(self.digest, early, b"res binder", self.digest().digest())
        self.finished = expand(self.digest, binder, b"finished", b"")

    def entry(self, age=1000):
        return vec16(self.identity) + struct.pack(">I", (age + self.add) & 0xFFFFFFFF)

    def bind(self, prefix):
        return hmac.digest(self.finished, self.digest(prefix).digest(), self.digest)


def offer(suite, tickets, *, before=b"", before_tags=b"", after=b"", after_tags=b"", **options):
    ids = vec16(before + b"".join(t.entry() for t in tickets) + after)
    empty = before_tags + b"".join(vec8(bytes(t.d)) for t in tickets) + after_tags
    wire = hello(suite, ids + vec16(empty), **options)
    prefix = wire[:-len(empty)-2]  # exclude the binders vector, including its length
    return prefix + vec16(before_tags + b"".join(vec8(t.bind(prefix)) for t in tickets) + after_tags)


def flip(data, i):
    changed = bytearray(data)
    changed[i] ^= 1
    return bytes(changed)


def schedule(peer, suite, now):
    a = Ticket(peer, suite, now)
    b = Ticket(peer, suite, now)
    check(a.identity != b.identity and a.nonce != b.nonce and a.psk != b.psk, "fresh ticket inputs")
    d = a.d
    wire = offer(suite, [a])
    peer.expect(3, wire, 0)
    peer.expect(2, offer(suite, [a], host=b"other.test"), 0, now=now)
    peer.expect(2, offer(suite, [a], host=None), 0, now=now)
    peer.expect(2, offer(suite, [a], alpn=b"http/1.1"), 0, now=now)
    peer.expect(2, offer(suite, [a], alpn=None), 0, now=now)
    peer.expect(2, offer(suite, [a], modes=b"\1\0"), 0, now=now)
    other = 0x1303 if suite == 0x1301 else 0x1301
    peer.expect(2, offer(other, [a]), 0, now=now)
    peer.expect(2, wire, 0, now=now-1)
    peer.expect(2, flip(wire, 6), -1, now=now)
    peer.expect(2, flip(wire, -d-4), -1, now=now)  # age is authenticated
    peer.expect(2, flip(wire, -1), -1, now=now)
    wrong = vec8(bytes(48 if d == 32 else 32))
    peer.expect(2, hello(suite, vec16(a.entry()) + vec16(wrong)), -1, now=now)
    # A bad first recognised binder is fatal even if a later one is good.
    both = offer(suite, [a, b])
    peer.expect(2, flip(both, -2*d-1), -1, now=now)
    # Never accept hashing the u16 binder vector length, a zero-padded
    # placeholder, or an adjusted handshake length instead of the prefix.
    prefix = wire[:-d-3]
    for wrong_prefix in (wire[:-d-1], wire[:-d] + bytes(d),
                         b"\1" + (len(prefix)-4).to_bytes(3, "big") + prefix[4:]):
        peer.expect(2, wire[:-d] + a.bind(wrong_prefix), -1, now=now)
    # Unknown, individually well-formed identities have independent sizes.
    unknown = vec16(b"?") + bytes(4)
    tag = vec8(bytes(255))
    multi = offer(suite, [a], before=unknown, before_tags=tag, modes=b"\3\x99\0\1",
                  host=b"SeRVeR.TeSt")
    peer.expect(2, multi, 2, a.psk, now+1)
    peer.expect(2, multi, 0, now=now+1)
    peer.expect(2, both, 2, b.psk, now+119)
    peer.expect(2, both, 0, now=now+119)
    expired = Ticket(peer, suite, now+120)
    peer.expect(2, offer(suite, [expired]), 0, now=now+240)
    peer.expect(2, offer(suite, [expired]), 0, now=now+121)


def syntax(peer, now):
    suite = 0x1301
    identity = vec16(b"id") + bytes(4)
    binder = vec8(bytes(32))
    body = vec16(identity) + vec16(binder)
    invalid = [
        hello(suite, modes=b""), hello(suite, modes=b"\0"), hello(suite, modes=b"\1\0\1"),
        hello(suite, body, modes=None), hello(suite, body, extra=ext(42, b"")),
        hello(suite, body, tail=ext(98, b"")), hello(suite, body, extra=ext(45, b"\1\1")),
        hello(suite, vec16(identity) + vec16(vec8(bytes(31)))),
        hello(suite, vec16(bytes(6)) + vec16(binder)),
        hello(suite, vec16(identity*2) + vec16(binder)),
        hello(suite, vec16(identity) + vec16(binder*2)),
        hello(suite, body+b"x"), hello(suite, body[:-1]), hello(suite, b""),
    ]
    for wire in invalid:
        for command in (2, 3):
            peer.expect(command, wire, -2, now=now)
    for modes in (None, b"\1\0", b"\1\x99"):
        peer.expect(1, bytes(96) + hello(suite, modes=modes), 0, now=now)
    # A valid candidate cannot hide a malformed trailing offer or be lost
    # because the malformed list happened to begin with that candidate.
    t = Ticket(peer, suite, now)
    peer.expect(2, offer(suite, [t], after=identity, after_tags=vec8(bytes(31))), -2, now=now)
    peer.expect(2, offer(suite, [t]), 1, t.psk, now=now)
    # A long, valid list also exercises the uint16 selected identity.
    t = Ticket(peer, suite, now)
    wire = offer(suite, [t], before=identity*300, before_tags=binder*300)
    peer.expect(2, wire, 301, t.psk, now=now)
    # The cache is bounded across handshakes, including unused tickets.
    fresh = [Ticket(peer, suite, now) for _ in range(5)]
    peer.expect(2, offer(suite, [fresh[0]]), 0, now=now)
    for t in fresh[1:]:
        peer.expect(2, offer(suite, [t]), 1, t.psk, now=now)


def run(binary):
    with subprocess.Popen([str(Path(binary).resolve())], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          env={"PATH": ""}) as proc:
        try:
            peer = Peer(proc)
            openssl(peer)
            for i, suite in enumerate((0x1301, 0x1302, 0x1303)):
                schedule(peer, suite, NOW + 2000 + i*1000)
            syntax(peer, NOW + 5000)
            peer.send(0)
            check(proc.wait(timeout=10) == 0, "peer failed")
            print(f"Passed {peer.count} offline TLS resumption cases ({binary})")
        finally:
            if proc.poll() is None:
                proc.kill()


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Usage: cache.py COMPILED_CACHE_PEER [...]")
    for path in sys.argv[1:]:
        run(path)
