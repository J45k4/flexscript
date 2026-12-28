"""HTTP/1.x over a real local TLS peer, including deliberate early EOF."""
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import tempfile

from peers import Authority, V12, V13, client, listener

assert __debug__
OK = b"HTTP/1.1 200 OK\r\n"
CHUNK = OK + b"Transfer-Encoding: chunked\r\n\r\n"
BINARY = bytes(range(256)) * 129
FIXED = OK + b"Content-Length: %d\r\n\r\n" % len(BINARY) + BINARY


def receive_request(sock, port):
    data = bytearray()
    while not data.endswith(b"\r\n\r\n"):
        block = sock.recv(2048)
        assert block and len(data) < 65536
        data.extend(block)
    expected = (b"GET /raw?x=1 HTTP/1.1\r\nHost: localhost:%d\r\n"
                b"Connection: close\r\nAccept-Encoding: identity\r\n\r\n" % port)
    assert data == expected, data[:256]


def check(binary, ca):
    total = 0
    directory = ca.path / "trust"
    directory.mkdir(exist_ok=True)
    (directory / "anchor.crt").write_bytes(ca.ca.read_bytes())
    malformed = ca.path / "invalid.pem"
    malformed.write_bytes(ca.ca.read_bytes() + b"invalid\n")

    def exchange(wire, body=None, *, close="clean", version=V13, alpn=True, options=(), trust=ca.ca,
                 pieces=(), rejected=False):
        nonlocal total
        protocols = ("http/1.1",) if alpn else ()
        ctx = ca.context("p256", version, protocols)
        with listener() as (server, port):
            args = [] if trust is None else ["--ca", trust]
            url = f"https://localhost:{port}/raw?x=1#fragment"
            with client(binary, "--verbose", *args, *options, url) as proc:
                raw, _ = server.accept()
                with raw:
                    raw.settimeout(4)
                    try:
                        tls = ctx.wrap_socket(raw, server_side=True)
                    except (ssl.SSLError, ConnectionError):
                        if not rejected:
                            raise
                    else:
                        with tls:
                            assert not rejected, "unexpectedly completed unauthenticated handshake"
                            assert tls.selected_alpn_protocol() == ("http/1.1" if alpn else None)
                            receive_request(tls, port)
                            pos = 0
                            try:
                                for end in (*pieces, len(wire)):
                                    if end > pos:
                                        tls.sendall(wire[pos:end])
                                    pos = end
                                if close == "clean":
                                    tls.unwrap().close()
                                elif close == "wait":
                                    # A complete request has arrived. Stall mid-body past the
                                    # client's deadline while the peer remains established.
                                    proc.wait(timeout=4)
                                else:
                                    assert close == "abrupt"
                                    # Closing the descriptor without unwrap omits close_notify.
                                    with socket.socket(fileno=tls.detach()) as transport:
                                        transport.shutdown(socket.SHUT_WR)
                            except (ssl.SSLError, ConnectionError):
                                if body is not None:
                                    raise
                out, err = proc.communicate(timeout=5)
                case = (binary, version, wire[:85], close, len(out), proc.returncode, err[:150])
                if body is None:
                    assert proc.returncode == 1 and not out and err, case
                    if close == "wait":
                        assert b"deadline" in err, case
                else:
                    assert proc.returncode == 0 and out == body, case
                    assert (b"HTTP/1.0 " if wire.startswith(b"HTTP/1.0 ") else b"HTTP/1.1 ") in err, case
                total += 1

    for version in (V12, V13):
        exchange(FIXED, BINARY, version=version, alpn=False, pieces=(1, 5, 28, 16383, 16387))
        exchange(OK + b"\r\n" + BINARY, BINARY, version=version, trust=directory)
        exchange(b"HTTP/1.0 200 Good\r\n\r\n" + BINARY, BINARY, version=version)
        exchange(OK + b"\r\npartial", close="abrupt", version=version)
        exchange(FIXED[:-1], version=version)
        exchange(CHUNK + b"1\r\nx\r\n0\r\n", version=version)
        # No TLS close is needed to recognize a complete framed message.
        exchange(FIXED, BINARY, close="abrupt", version=version)
        exchange(b"HTTP/1.1 103 Early Hints\r\nX-Preload: ok\r\n\r\n" + CHUNK +
                 b"3;x=1\r\n\x00\xffz\r\n1\r\n!\r\n0\r\nX-Post: value\r\n\r\n",
                 b"\x00\xffz!", version=version, pieces=range(1, 95, 3))
    exchange(b"HTTP/1.1 205 Reset Content\r\nContent-Length: 0\r\n\r\n", b"")
    exchange(b"HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n")
    exchange(b"HTTP/1.1 205 Reset Content\r\n\r\nx")
    exchange(b"HTTP/1.1 301 Moved\r\nLocation: /a\r\nLocation: /b\r\n\r\n")
    exchange(b"HTTP/1.1 101 Switching Protocols\r\n\r\n")
    for fields in (b"Bad Name: x", b"\tX: x", b"X: a\0b", b"X: z\x7f", b"X: z\nY: x",
                   b"Content-Length: -1", b"Content-Length: 9223372036854775808",
                   b"Content-Length: 0\r\nContent-Length: 0",
                   b"Content-Length: 0\r\nTransfer-Encoding: chunked",
                   b"Transfer-Encoding: identity", b"Content-Encoding: deflate",
                   b"X: " + b"a"*8190, b"X: y\r\n"*129):
        exchange(OK + fields + b"\r\n\r\n")
    for chunk in (b"xyz\r\n", b"8000000000000000\r\n", b"1\r\nxXX", b"0\r\nHost: a\r\n\r\n"):
        exchange(CHUNK + chunk)
    exchange(CHUNK + b"2\r\nhi\r\n1\r\n!\r\n0\r\n\r\n", options=("--max-bytes", "2"))
    exchange(OK + b"Content-Length: 8\r\n\r\nhello", close="wait", options=("--timeout-ms", "1200"))
    exchange(b"", alpn=False, options=("--http2",), rejected=True)
    exchange(b"", trust=None, rejected=True)
    # A bad explicit store fails before opening a socket. No implicit retry.
    for path in (malformed, ca.path / "does-not-exist"):
        with listener() as (server, port):
            proc = subprocess.run([binary, "--ca", path, f"https://127.0.0.1:{port}/"],
                                  env={"PATH": ""}, capture_output=True, timeout=4)
            assert proc.returncode == 1 and not proc.stdout and b"CA store" in proc.stderr
            server.setblocking(False)
            try:
                server.accept()
            except BlockingIOError:
                total += 1
            else:
                raise AssertionError("connected after trust loading failed")
    print(f"{Path(binary).name} passed {total} HTTP/1.x framing, shutdown and trust checks", flush=True)


if __name__ == "__main__":
    assert len(sys.argv) > 1
    with tempfile.TemporaryDirectory(prefix="flexscript-http1-") as directory:
        authority = Authority(directory)
        for executable in sys.argv[1:]:
            check(executable, authority)
