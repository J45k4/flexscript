"""Drive the compiled Flexscript TLS socket client against a Python/OpenSSL peer."""
from pathlib import Path
import socket
import ssl
import sys
import tempfile
import time

from peers import Authority, V12, V13, client, listener

assert __debug__
PAYLOAD = (bytes(range(256)) * 193)[:49177]
CIPHERS = {
    0xC02B: "ECDHE-ECDSA-AES128-GCM-SHA256",
    0xC02C: "ECDHE-ECDSA-AES256-GCM-SHA384",
    0xC02F: "ECDHE-RSA-AES128-GCM-SHA256",
    0xC030: "ECDHE-RSA-AES256-GCM-SHA384",
    0xCCA8: "ECDHE-RSA-CHACHA20-POLY1305",
    0xCCA9: "ECDHE-ECDSA-CHACHA20-POLY1305",
    0x1301: "TLS_AES_128_GCM_SHA256",
    0x1302: "TLS_AES_256_GCM_SHA384",
    0x1303: "TLS_CHACHA20_POLY1305_SHA256",
}
H2 = ("h2", "http/1.1")
H1 = ("http/1.1",)


def exchange(exe, ca, kind="rsa", version=None, *, pin=0, mask=3, protocols=H2, group=29,
             host="localhost", ip="127.0.0.1", low=V12, high=V13, expected=None, rotate=False,
             trust=None, reject=False, truncate=False, **options):
    chosen = expected or version or V13
    names = []
    ctx = ca.context(kind, version, protocols, **options)
    ctx.set_servername_callback(lambda sock, name, ctx: names.append(name))
    alpn = next((v for v in protocols if mask & (2 if v == "h2" else 1)), None)
    selected = {None: 0, "http/1.1": 1, "h2": 2}[alpn]
    with listener(ip) as (server, port), client(exe, trust or ca.bundle, host, port, 6000, mask,
            int(low), int(high), pin, group, int(chosen), pin, selected, int(rotate)) as proc:
        try:
            raw, _ = server.accept()
            raw.settimeout(5)
            with raw:
                try:
                    sock = ctx.wrap_socket(raw, server_side=True)
                except (ssl.SSLError, ConnectionError):
                    if not reject:
                        raise
                else:
                    with sock:
                        assert not reject, "client completed an invalid handshake"
                        assert sock.version() == ("TLSv1.3" if chosen == V13 else "TLSv1.2")
                        assert sock.selected_alpn_protocol() == alpn
                        if pin:
                            assert sock.cipher()[0] == CIPHERS[pin], sock.cipher()
                        assert names and all(name == (None if host == ip else host) for name in names), names
                        received = bytearray()
                        while len(received) < len(PAYLOAD):
                            part = sock.recv(16384)
                            assert part
                            received.extend(part)
                        assert bytes(received) == PAYLOAD
                        for a, b in ((0, 1), (1, 2003), (2003, len(PAYLOAD))):
                            sock.sendall(PAYLOAD[a:b])
                        if not truncate:
                            sock.unwrap().close()
            out, err = proc.communicate(timeout=7)
            assert not out and not err
            assert proc.returncode == (4 if reject else 14 if truncate else 0), proc.returncode
        except Exception:
            if proc.poll() is None:
                proc.kill()
            print("TLS peer failure", exe, kind, version, hex(pin), host, options, names,
                  proc.communicate(), proc.returncode, file=sys.stderr)
            raise


def timeout(exe, ca):
    with listener() as (server, port), client(exe, ca.ca, "localhost", port, 350, 3,
            int(V12), int(V13), 0, 29, int(V13), 0, 0, 0) as proc:
        raw, _ = server.accept()
        with raw:
            raw.settimeout(2)
            assert raw.recv(4096)
            start = time.monotonic()
            out, err = proc.communicate(timeout=2)
            assert proc.returncode == 4 and not out and not err and time.monotonic() - start < 1.8


def check(exe, ca):
    total = 0

    def run(*args, **kwargs):
        nonlocal total
        exchange(exe, ca, *args, **kwargs)
        total += 1

    for kind in ("rsa", "ed25519", "p256", "p384", "p521"):
        run(kind)
    for pin, name in CIPHERS.items():
        if pin >= 0xC000:
            run("rsa" if "RSA" in name else "p256", V12, pin=pin, cipher=name)
        else:
            run("rsa", V13, pin=pin, rotate=True)
    for version in (V12, V13):
        run("rsa", version, host="127.0.0.1", trust=ca.der)
        run("p256", version, host="match.svc.localhost", trust=ca.ca, protocols=H1)
        run("rsa", version, curve="prime256v1", optional=True)
        run("rsa", version, mask=0, protocols=())
        run("rsa", version, protocols=(), mask=3)
        run("rsa", version, mask=1)
        run("rsa", version, mask=2, protocols=(), reject=True)
        run("rsa", version, trust=ca.other, reject=True)
        run("rsa", version, expired=True, reject=True)
        run("rsa", version, incomplete=True, reject=True)
        run("rsa", version, host="other.localhost", reject=True)
        run("rsa", version, truncate=True)
    run("p384", V13, group=23, curve="X25519")
    run("p256", high=V12, expected=V12)
    run("rsa", V12, low=V13, reject=True)
    run("rsa", V13, high=V12, reject=True)
    timeout(exe, ca)
    total += 1
    try:
        with listener("::1"):
            pass
    except OSError:
        print("IPv6 loopback unavailable")
    else:
        run("ed25519", V13, host="::1", ip="::1")
    print(f"{Path(exe).name} passed {total} TLS loopback checks", flush=True)


def check_connect(exe, ca):
    for version in (V12, V13):
        ctx = ca.context(version=version)
        ctx.num_tickets = 0
        for root in (ca.ca, ca.other):
            with listener() as (server, port), client(exe, "localhost", port, root) as proc:
                raw, _ = server.accept()
                with raw:
                    raw.settimeout(4)
                    try:
                        sock = ctx.wrap_socket(raw, server_side=True)
                    except (ssl.SSLError, ConnectionError):
                        assert root == ca.other
                    else:
                        with sock:
                            assert root == ca.ca and sock.selected_alpn_protocol() is None
                            assert sock.recv(1) == b""
                output, err = proc.communicate(timeout=6)
                if root == ca.ca:
                    assert proc.returncode == 0 and not err
                    assert output == (b"TLS 1.2\n" if version == V12 else b"TLS 1.3\n")
                else:
                    assert proc.returncode == 1 and not output and err
    print(f"{Path(exe).name} passed 4 TLS connection example checks", flush=True)


if __name__ == "__main__":
    assert len(sys.argv) > 1
    with tempfile.TemporaryDirectory(prefix="flexscript-tls-") as directory:
        authority = Authority(directory)
        connect = sys.argv[1] == "--connect"
        binaries = sys.argv[2:] if connect else sys.argv[1:]
        assert binaries
        for binary in binaries:
            (check_connect if connect else check)(binary, authority)
