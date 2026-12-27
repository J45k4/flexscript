"""Optional TLS 1.3 interoperability tests. No network, trust-store changes or third-party Python packages."""
import base64
import os
from pathlib import Path
import re
import select
import ssl
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
FIXTURES = (HERE.parent / "fixtures/tls13.flex").read_text()


def pem(label, data):
    return f"-----BEGIN {label}-----\n{base64.encodebytes(data).decode()}-----END {label}-----\n"


def cert(which):
    body = FIXTURES.split(f"fn trace_{which}(p)", 1)[1]
    return pem("CERTIFICATE", bytes.fromhex(re.search(r'crypto_unhex\("([0-9a-f]+)"', body)[1]))


def drive(child, incoming, outgoing, operation, *args):
    """Pump an OpenSSL memory BIO through the native peer's two pipes."""
    while True:
        try:
            result = operation(*args)
            waiting = False
        except ssl.SSLWantReadError:
            waiting = True
        while outgoing.pending:
            if not select.select([], [child.stdin], [], 15)[1]:
                raise TimeoutError("native TLS peer did not read its input")
            # Keep each write within the Linux atomic pipe write limit.
            chunk = outgoing.read(4096)
            if child.stdin.write(chunk) != len(chunk):
                raise IOError("short write to native TLS peer")
        if not waiting:
            return result
        if not select.select([child.stdout], [], [], 15)[0]:
            raise TimeoutError("native TLS peer did not respond")
        chunk = child.stdout.read(4096)
        if not chunk:
            raise EOFError("native TLS peer closed the pipe")
        incoming.write(chunk)


def test(peer, directory, native_server, ed, chacha):
    mode = f"{int(native_server)}{int(ed)}{int(chacha)}"
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT if native_server else ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ctx.maximum_version = ssl.TLSVersion.TLSv1_3
    ctx.set_ecdh_curve("X25519")
    if native_server:
        ctx.load_verify_locations(cadata=cert("root"))
    else:
        # PKCS#8 headers for the deliberately public 01..20 test keys.
        head = ("302e020100300506032b657004220420" if ed else
                "3041020100301306072a8648ce3d020106082a8648ce3d030107042730250201010420")
        fixture = directory / "temporary-test.pem"
        fixture.write_text(cert("ed" if ed else "ec") +
                           pem("PRIVATE KEY", bytes.fromhex(head) + bytes(range(1, 33))))
        ctx.load_cert_chain(fixture)
    incoming, outgoing = ssl.MemoryBIO(), ssl.MemoryBIO()
    conn = ctx.wrap_bio(incoming, outgoing, server_side=not native_server,
                        server_hostname="server.test" if native_server else None)
    with subprocess.Popen([peer, mode], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          env={"PATH": ""}, bufsize=0) as child:
        def run(operation, *args):
            return drive(child, incoming, outgoing, operation, *args)

        def exact(n):
            buf = bytearray()
            while len(buf) < n:
                part = run(conn.read, n - len(buf))
                if not part:
                    raise EOFError("unexpected close")
                buf.extend(part)
            return bytes(buf)

        try:
            run(conn.do_handshake)
            assert conn.version() == "TLSv1.3"
            if not native_server:
                assert conn.cipher()[0] == ("TLS_CHACHA20_POLY1305_SHA256" if chacha else "TLS_AES_128_GCM_SHA256")
            assert exact(15) == b"from flexscript"
            # One full record followed by a short record. Read each echo
            # before sending more so neither peer needs a large pipe buffer.
            for payload in (bytes(range(256)) * 64, bytes(range(256))):
                assert run(conn.write, payload) == len(payload)
                assert exact(len(payload)) == payload
            run(conn.unwrap)
            assert child.wait(timeout=5) == 0
        except BaseException:
            if child.poll() is None:
                child.kill()
            print(f"TLS mode {mode}, native peer exit {child.wait()}", file=sys.stderr)
            raise


def main():
    if not __debug__:
        raise RuntimeError("Run without -O so validation is enabled")
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory() as path:
        directory = Path(path)
        peer = directory / "tls-peer"
        for pipeline in ["ir", "direct"]:
            subprocess.run([compiler, "--native-pipeline", pipeline, HERE / "tls13-peer.flex",
                            "-o", peer], check=True)
            for ed in [False, True]:
                test(peer, directory, True, ed, False)
                for chacha in [False, True]:
                    test(peer, directory, False, ed, chacha)
            print(f"TLS 1.3 {pipeline} passed 6 exchanges with {ssl.OPENSSL_VERSION}")


if __name__ == "__main__":
    main()
