"""Strict, loopback-only peers for the installed native HTTPS example."""
from contextlib import ExitStack, contextmanager
import errno
import hashlib
from pathlib import Path
import select
import socket
import ssl
import subprocess
import sys
import tempfile

from cryptography import x509
from cryptography.hazmat.primitives import serialization as ser
from server13 import credentials
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "https"))
from peers import Authority, V12, V13, client

HELLO = b"Hello from Flexscript!\n"
GET = b"GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"


def announcement(proc):
    assert select.select([proc.stdout], [], [], 10)[0], "no port announcement"
    line = proc.stdout.readline()
    assert line and line.strip().isdigit(), (proc.args, proc.communicate(timeout=2))
    port = int(line)
    assert 0 < port <= 65535
    return port


@contextmanager
def serve(exe, identity, *options):
    with client(exe, *identity, "--port", 0, *options) as proc:
        yield announcement(proc)
        assert proc.poll() is None, (proc.returncode, proc.stderr.read())


def context(ca, version=None, protocols=("http/1.1",), cert=None):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.minimum_version = version or V12
    ctx.maximum_version = version or V13
    ctx.load_verify_locations(cafile=ca)
    if protocols:
        ctx.set_alpn_protocols(protocols)
    if cert:
        ctx.load_cert_chain(*cert)
    return ctx


@contextmanager
def connect(port, ctx, name="localhost", ip="127.0.0.1", session=None):
    with socket.create_connection((ip, port), timeout=10) as raw:
        with ctx.wrap_socket(raw, server_hostname=name, session=session,
                             suppress_ragged_eofs=False) as tls:
            yield tls


def reply(tls, request=GET, status=200, expected=HELLO, head=False):
    if request:
        tls.sendall(request)
    chunks = []
    while True:
        buf = tls.recv(65536)
        if not buf:
            break
        chunks.append(buf)
    header, body = b"".join(chunks).split(b"\r\n\r\n", 1)
    lines = header.split(b"\r\n")
    assert lines[0].startswith(f"HTTP/1.1 {status} ".encode()), lines
    assert lines.count(b"Connection: close") == 1
    assert lines.count(b"Content-Length: %d" % len(expected)) == 1, lines
    assert body == (b"" if head else expected), (len(body), len(expected))
    return lines


def h2_get(port, ca, version, expected=HELLO, cert=None, status=200):
    args = [
        "curl", "--disable", "--noproxy", "*", "--silent", "--show-error",
        "--http2", "--tlsv1.2" if version == V12 else "--tlsv1.3",
        "--tls-max", "1.2" if version == V12 else "1.3", "--max-time", "10",
        "--cacert", ca, "--resolve", f"localhost:{port}:127.0.0.1",
        "-w", "%{http_version} %{http_code}",
    ]
    if cert:
        args.extend(["--cert", cert[0], "--key", cert[1]])
    result = subprocess.run([*args, f"https://localhost:{port}/"],
                            capture_output=True, timeout=15)
    assert result.returncode == 0 and result.stdout == expected + f"2 {status}".encode(), result


def simple(exe, authority):
    for kind in ("p256", "rsa", "ed25519"):
        with serve(exe, authority.identity(kind)) as port:
            for version in (V12, V13):
                with connect(port, context(authority.ca, version)) as tls:
                    assert tls.version() == ("TLSv1.2" if version == V12 else "TLSv1.3")
                    assert tls.selected_alpn_protocol() == "http/1.1"
                    reply(tls)
                print(f"{Path(exe).name} {kind} {version.name} HTTP/1.1 verified", flush=True)
                h2_get(port, authority.ca, version)
                print(f"{Path(exe).name} {kind} {version.name} HTTP/2 verified", flush=True)


def rejected(port, ctx, name="localhost"):
    # TLS 1.3 completes on the client before the server sees client auth.
    # No application response may be available in either failure case.
    try:
        with connect(port, ctx, name) as tls:
            tls.sendall(GET)
            assert not tls.recv(1), "unexpected application data"
    except (ssl.SSLError, ConnectionResetError, BrokenPipeError):
        pass


def ipv6(exe, authority):
    try:
        with socket.socket(socket.AF_INET6) as probe:
            probe.bind(("::1", 0))
    except OSError as exc:
        if exc.errno not in (errno.EADDRNOTAVAIL, errno.EAFNOSUPPORT, errno.EPROTONOSUPPORT):
            raise
        print("IPv6 loopback unavailable", flush=True)
        return
    with serve(exe, authority.identity("p256"), "--bind", "::1") as port:
        for version in (V12, V13):
            with connect(port, context(authority.ca, version), "::1", "::1") as tls:
                reply(tls, GET.replace(b"localhost", f"[::1]:{port}".encode()))
            with connect(port, context(authority.ca, version), ip="::1") as tls:
                reply(tls)
    print("IPv6 loopback with IP and DNS authorities passed", flush=True)


def routing(exe, authority):
    default = authority.identity("p256")
    wildcard = authority.identity("rsa")
    exact = authority.identity("ed25519")
    routes = ("--sni", "*.svc.localhost", *wildcard,
              "--sni", "ONE.svc.localhost", *exact)
    with serve(exe, default, *routes) as port:
        for host, identity in (("localhost", default), ("one.svc.localhost", exact),
                               ("two.svc.localhost", wildcard), ("127.0.0.1", default)):
            leaf = x509.load_pem_x509_certificate(identity[0].read_bytes())
            with connect(port, context(authority.ca), host) as tls:
                assert tls.getpeercert(True) == leaf.public_bytes(ser.Encoding.DER)
                reply(tls, GET.replace(b"localhost", f"{host}:{port}".encode()))
        with connect(port, context(authority.ca)) as tls:
            reply(tls, GET.replace(b"localhost", b"LOCALHOST."))
        for host in ("127.0.0.1", "localhost"):
            with connect(port, context(authority.ca), host) as tls:
                reply(tls, GET.replace(b"localhost", b"one.svc.localhost."), 421, b"")
        with connect(port, context(authority.ca, protocols=())) as tls:
            assert tls.selected_alpn_protocol() is None
            reply(tls)
        rejected(port, context(authority.other))
        rejected(port, context(authority.ca, protocols=["unused"]))
    with serve(exe, default, *routes, "--require-sni") as port:
        # Both names are covered by the default certificate. Only an
        # explicit SNI match is sufficient in strict mode.
        rejected(port, context(authority.ca), "127.0.0.1")
        rejected(port, context(authority.ca), "localhost")
        with connect(port, context(authority.ca), "one.svc.localhost") as tls:
            reply(tls, GET.replace(b"localhost", b"one.svc.localhost"))
    with serve(exe, default, "--tls13", "--http1") as port:
        rejected(port, context(authority.ca, V12))
        rejected(port, context(authority.ca, V13, ["h2"]))
        with connect(port, context(authority.ca, V13, ["h2", "http/1.1"])) as tls:
            assert tls.selected_alpn_protocol() == "http/1.1"
            reply(tls)
    with serve(exe, default, "--tls12", "--http2") as port:
        rejected(port, context(authority.ca, V13, ["h2"]))
        rejected(port, context(authority.ca, V12, []))
        rejected(port, context(authority.ca, V12))
        with connect(port, context(authority.ca, V12, ["http/1.1", "h2"])) as tls:
            assert tls.selected_alpn_protocol() == "h2"
    print("SNI precedence, authority, strict routing and ALPN policy passed", flush=True)


def resumption(exe, authority):
    with serve(exe, authority.identity("p256"), "--resume") as port:
        for version in (V12, V13):
            ctx = context(authority.ca, version)
            with connect(port, ctx) as tls:
                assert not tls.session_reused
                reply(tls)
                original = tls.session
                assert original.has_ticket if version == V13 else original.id
            with connect(port, ctx, session=original) as tls:
                assert tls.session_reused, version
                reply(tls)
            # A TLS 1.3 ticket is single-use. The TLS 1.2 session ID
            # remains usable until its original expiry or eviction.
            with connect(port, ctx, session=original) as tls:
                assert tls.session_reused == (version == V12), version
                reply(tls)
                fresh = tls.session
            with connect(port, ctx, "one.svc.localhost", session=fresh) as tls:
                assert not tls.session_reused, "resumption crossed a hostname"
                reply(tls, GET.replace(b"localhost", b"one.svc.localhost"))
                fresh = tls.session
            ctx.set_alpn_protocols(["h2"])
            with connect(port, ctx, "one.svc.localhost", session=fresh) as tls:
                assert not tls.session_reused, "resumption crossed an ALPN selection"
                assert tls.selected_alpn_protocol() == "h2"
    print("TLS 1.2 session IDs and TLS 1.3 tickets passed reuse and scope checks", flush=True)


def client_identity(path, name, issuer, kind="p256"):
    chain, key = path / (name + ".crt"), path / (name + ".key")
    leaf, priv = credentials(kind, client=True, issuer=issuer)
    chain.write_bytes(leaf.public_bytes(ser.Encoding.PEM))
    key.write_bytes(priv.private_bytes(ser.Encoding.PEM, ser.PrivateFormat.PKCS8, ser.NoEncryption()))
    return chain, key


def mutual(exe, authority):
    issuer = credentials("p256")
    ca = authority.path / "client-ca.crt"
    ca.write_bytes(issuer[0].public_bytes(ser.Encoding.PEM))
    trusted = [client_identity(authority.path, "user-" + kind, issuer, kind)
               for kind in ("rsa", "p256", "ed25519")]
    other = client_identity(authority.path, "other", credentials("p256"))
    identity = authority.identity("p256")
    with serve(exe, identity, "--client-ca", ca) as port:
        for version in (V12, V13):
            rejected(port, context(authority.ca, version))
            rejected(port, context(authority.ca, version, cert=other))
            for cert in trusted:
                with connect(port, context(authority.ca, version, cert=cert)) as tls:
                    reply(tls)
                    assert not tls.session_reused and not tls.session.has_ticket
    with serve(exe, identity, "--client-ca", authority.ca) as port:
        # Correct issuer and key usage, but only serverAuth in the EKU.
        for version in (V12, V13):
            rejected(port, context(authority.ca, version, cert=identity))
    for opts in [("--client-ca", ca, "--resume"), ("--resume", "--client-ca", ca),
                 ("--client-ca", authority.path / "missing"), ("--require-sni",),
                 ("--sni", "localhost", *identity, "--sni", "LOCALHOST", *identity),
                 ("--http1", "--http2"), ("--tls13", "--tls12"), ("--port", 65536),
                 ("--bind", "localhost"), ("--max-body", -1), ("--timeout-ms", 0)]:
        with client(exe, *identity, "--port", 0, *opts) as proc:
            out, err = proc.communicate(timeout=5)
            assert proc.returncode == 1 and not out and err, opts
    print("Mutual TLS and rejected startup configurations passed", flush=True)


def post(n, expect=False):
    return (b"POST /echo HTTP/1.1\r\nHost: localhost\r\nContent-Length: %d\r\n" % n
            + (b"Expect: 100-continue\r\n" if expect else b"") + b"\r\n")


def metadata(exe, authority):
    issuer = credentials("p256")
    ca = authority.path / "metadata-ca.crt"
    ca.write_bytes(issuer[0].public_bytes(ser.Encoding.PEM))
    identity = authority.identity("p256")
    finish = GET.replace(b"GET / ", b"GET /finish ")
    with client(exe, *identity, ca) as proc:
        port = announcement(proc)
        for version in (V12, V13):
            for kind in ("p256", "ed25519", "rsa"):
                cert = client_identity(authority.path, "metadata-" + kind, issuer, kind)
                leaf = x509.load_pem_x509_certificate(cert[0].read_bytes())
                digest = hashlib.sha256(leaf.public_bytes(ser.Encoding.DER)).digest()
                ctx = context(authority.ca, version, cert=cert)
                with connect(port, ctx) as tls:
                    reply(tls, expected=digest)
                h2_get(port, authority.ca, version, digest, cert)
        with connect(port, ctx) as tls:
            reply(tls, finish, expected=digest)
        assert proc.communicate(timeout=5) == (b"", b"") and proc.returncode == 0
    with client(exe, *identity, "--resume") as proc:
        port = announcement(proc)
        for version in (V12, V13):
            ctx = context(authority.ca, version)
            with connect(port, ctx) as tls:
                reply(tls, expected=b"fresh")
                session = tls.session
            with connect(port, ctx, session=session) as tls:
                assert tls.session_reused
                reply(tls, expected=b"resumed")
            with connect(port, ctx) as tls:
                tls.sendall(post(4).replace(b"/echo ", b"/abort ") + b"data")
                try:
                    assert not tls.recv(1)
                except (ssl.SSLEOFError, ConnectionResetError):
                    pass
        with connect(port, context(authority.ca)) as tls:
            reply(tls, finish, expected=b"fresh")
        assert proc.communicate(timeout=5) == (b"", b"") and proc.returncode == 0
    print(f"{Path(exe).name} authenticated metadata, abort and listener release passed", flush=True)


def framing(exe, authority):
    ctx = context(authority.ca)
    with serve(exe, authority.identity("p256")) as port:
        with connect(port, ctx) as tls:
            reply(tls, GET.replace(b"GET /", b"HEAD /?a=1"), head=True)
        with connect(port, ctx) as tls:
            assert b"Allow: POST" in reply(tls, GET.replace(b"/ ", b"/echo "), 405, b"")
        with connect(port, ctx) as tls:
            reply(tls, GET.replace(b"/ ", b"/missing "), 404, b"")
        with connect(port, ctx) as tls:
            for octet in post(5, True):
                tls.sendall(bytes([octet]))
            assert tls.recv(100) == b"HTTP/1.1 100 Continue\r\n\r\n"
            tls.sendall(b"\0a\r")
            lines = reply(tls, b"\n\xff", 200, b"\0a\r\n\xff")
            assert b"Cache-Control: no-store" in lines and b"X-Content-Type-Options: nosniff" in lines
        data = bytes(range(256)) * 1024
        with connect(port, ctx) as tls:
            reply(tls, post(len(data)) + data, 200, data)
        with connect(port, ctx) as tls:
            reply(tls, post(0), 200, b"")
        # A terminator in the last four legal bytes is still a full header.
        prefix = GET[:-2] + b"X-Boundary: "
        with connect(port, ctx) as tls:
            reply(tls, prefix + b"x" * (8188 - len(prefix)) + b"\r\n\r\n")
        cases = [
            (b"GET / HTTP/1.1\r\n\r\n", 400),
            (GET.replace(b"localhost", b"localhost:0"), 400),
            (GET.replace(b"/ ", b"/%zz "), 400),
            (GET[:-2] + b"Host: localhost\r\n\r\n", 400),
            (GET[:-2] + b"Expect: missing\r\n\r\n", 417),
            (GET[:-2] + b"Upgrade: websocket\r\n\r\n", 501),
            (GET[:-2] + b"Transfer-Encoding: chunked\r\n\r\n", 400),
            (post(0)[:-2] + b"Content-Length: 0\r\n\r\n", 400),
            (post(0) + b"x", 400),
            (post(1048577, True), 413),
            (prefix + b"x" * (8189 - len(prefix)) + b"\r\n\r\n", 431),
        ]
        for request, status in cases:
            with connect(port, ctx) as tls:
                reply(tls, request, status, b"")
    print("HTTP/1.1 fragmented requests, binary bodies and exact framing passed", flush=True)


def isolation(exe, authority):
    ctx = context(authority.ca)
    with serve(exe, authority.identity("p256"), "--budget", 64,
               "--max-body", 128, "--timeout-ms", 2000) as port:
        with ExitStack() as stack:
            # Several silent handshakes and a partial request cannot keep
            # an independent peer from negotiating or receiving a response.
            stalled = [stack.enter_context(socket.create_connection(("127.0.0.1", port), timeout=6))
                       for _ in range(8)]
            slow = stack.enter_context(connect(port, ctx))
            slow.sendall(post(40, True))
            assert slow.recv(100) == b"HTTP/1.1 100 Continue\r\n\r\n"
            with connect(port, ctx) as tls:
                reply(tls, post(25, True), 503, b"")
            with connect(port, ctx) as tls:
                reply(tls)
            reply(slow, b"x" * 40, 200, b"x" * 40)
            with connect(port, ctx) as tls:
                reply(tls, post(64) + b"a" * 64, 200, b"a" * 64)
            for sock in stalled:
                assert sock.recv(1) == b""
        with connect(port, ctx) as tls:
            reply(tls)
    with serve(exe, authority.identity("p256"), "--budget", 64) as port:
        # The HTTP/1 reservation is already live when 100 Continue
        # arrives. HTTP/2 can still queue an empty 503 at zero credit.
        with connect(port, ctx) as pending:
            pending.sendall(post(64, True))
            assert pending.recv(100) == b"HTTP/1.1 100 Continue\r\n\r\n"
            h2_get(port, authority.ca, V13, expected=b"", status=503)
            reply(pending, b"x" * 64, expected=b"x" * 64)
        h2_get(port, authority.ca, V13)
    print("Concurrent handshakes, shared HTTP/1 and HTTP/2 budget, deadlines and reclamation passed",
          flush=True)


def main():
    assert len(sys.argv) > 1
    with tempfile.TemporaryDirectory() as directory:
        authority = Authority(directory)
        if sys.argv[1] == "--metadata":
            assert len(sys.argv) > 2
            for exe in sys.argv[2:]:
                metadata(exe, authority)
            return
        for exe in sys.argv[1:]:
            simple(exe, authority)
            ipv6(exe, authority)
            routing(exe, authority)
            resumption(exe, authority)
            mutual(exe, authority)
            framing(exe, authority)
            isolation(exe, authority)
            with serve(exe, authority.identity("p256")) as port:
                subprocess.run(["node", Path(__file__).with_suffix(".mjs"), str(port), authority.ca],
                               check=True, timeout=40)


if __name__ == "__main__":
    main()
