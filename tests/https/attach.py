"""Supply a connected socket and a DER root to a confined native TLS client."""
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import tempfile

from peers import Authority, V12, V13

assert __debug__ and len(sys.argv) > 1


def exercise(binary, ca, version, mode):
    ctx = ca.context("rsa", version, ("http/1.1",))
    a, b = socket.socketpair()
    with a, b, subprocess.Popen([binary, str(mode)], env={"PATH": ""}, stdin=subprocess.PIPE,
                                stdout=a, stderr=subprocess.PIPE) as proc:
        a.close()
        b.settimeout(5)
        try:
            proc.stdin.write(ca.der.read_bytes())
            proc.stdin.close()
            proc.stdin = None
            if mode in (2, 4):
                # Missing trust, clock or entropy must fail before even
                # the ClientHello. The descriptor must be consumed too.
                assert b.recv(1) == b""
            else:
                try:
                    tls = ctx.wrap_socket(b, server_side=True)
                except (ssl.SSLError, ConnectionError):
                    if mode != 1:
                        raise
                else:
                    with tls:
                        assert mode != 1
                        received = bytearray()
                        while len(received) < 5:
                            part = tls.recv(5 - len(received))
                            assert part
                            received.extend(part)
                        assert received == b"hello"
                        tls.sendall(b"world")
                        if mode != 3:
                            tls.unwrap().close()
            _, err = proc.communicate(timeout=6)
            assert not proc.returncode and not err, (binary, version, mode, proc.returncode, err)
        except Exception:
            if proc.poll() is None:
                proc.kill()
            print(binary, version, mode, proc.communicate(), proc.returncode, file=sys.stderr)
            raise


if __name__ == "__main__":
    denied = sys.argv[1] == "--denied"
    binaries = sys.argv[2:] if denied else sys.argv[1:]
    assert binaries
    with tempfile.TemporaryDirectory(prefix="flexscript-attach-") as directory:
        authority = Authority(directory)
        for exe in binaries:
            if denied:
                exercise(exe, authority, V13, 4)
                print(f"{Path(exe).name} closed before sending a ClientHello", flush=True)
            else:
                for protocol in (V12, V13):
                    for case in range(4):
                        exercise(exe, authority, protocol, case)
                print(f"{Path(exe).name} passed 8 attached-socket and descriptor ownership checks", flush=True)
