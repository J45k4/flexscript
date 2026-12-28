"""Verify persistent native forwarding on a disposable loopback OpenSSH peer."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, ExitStack
import os
from pathlib import Path
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile

from fixture import temporary_peer


ROOT = Path(__file__).resolve().parents[2]
LOOPBACK = "127.0.0.1"
TIMEOUT = 12
HELLO = b"\x05\x02\x02\x00"


def exact(sock, count):
    data = bytearray()
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        assert chunk, (len(data), count)
        data.extend(chunk)
    return data


def closed(sock):
    try:
        assert sock.recv(1) == b""
    except ConnectionResetError:
        pass  # Rejection may drop an unread prefix.


def connect(port):
    return socket.create_connection((LOOPBACK, port), timeout=TIMEOUT)


def accept(listener):
    sock, peer = listener.accept()
    assert peer[0] == LOOPBACK
    sock.settimeout(TIMEOUT)
    return sock


def request(port, domain=None):
    address = b"\x01" + socket.inet_aton(LOOPBACK)
    if domain is not None:
        address = bytes((3, len(domain))) + domain
    return b"\x05\x01\x00" + address + port.to_bytes(2, "big")


def reply(sock, code):
    packet = exact(sock, 10)
    assert packet == bytes((5, code, 0, 1)) + bytes(6), packet


def negotiate(sock):
    sock.sendall(HELLO)
    assert exact(sock, 2) == b"\x05\x00"


def send_final(sock, payload):
    sock.sendall(payload)
    sock.shutdown(socket.SHUT_WR)


def exchange(client, target, payload, response):
    send_final(client, payload)
    assert exact(target, len(payload)) == payload and target.recv(1) == b""
    send_final(target, response)
    assert exact(client, len(response)) == response and client.recv(1) == b""


def invalid(socks, target_port, denied_port):
    for greeting in (b"\x05\x00", b"\x04\x01\x00", b"\x05\x02\x01\x02"):
        with connect(socks) as client:
            client.sendall(greeting)
            assert exact(client, 2) == b"\x05\xff"
            closed(client)
    for message, code in (
        (b"\x05\x02\x00\x01", 7),  # BIND
        (b"\x05\x03\x00\x01", 7),  # UDP ASSOCIATE
        (b"\x05\x01\x01\x01", 1),  # reserved byte
        (b"\x05\x01\x00\x05", 8),
        (b"\x05\x01\x00\x03\x00", 8),
        (request(target_port, b"127.0.0.1\x00bad"), 8),
        (request(0), 8),
        (request(denied_port), 5),
        # PermitOpen is deliberately literal. No local DNS substitution.
        (request(target_port, b"localhost"), 5),
        (b"\x05\x01\x00\x04" + socket.inet_pton(socket.AF_INET6, "::1")
         + target_port.to_bytes(2, "big"), 5),
    ):
        with connect(socks) as client:
            negotiate(client)
            client.sendall(message)
            reply(client, code)
            closed(client)


def concurrent(ports, listener, denied_port):
    local, socks, remote, unavailable = ports
    port = listener.getsockname()[1]
    with ExitStack() as stack:
        # An incomplete SOCKS greeting cannot delay another connection.
        partial = stack.enter_context(connect(socks))
        partial.sendall(HELLO[:1])
        a = stack.enter_context(connect(local))
        a.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8192)
        target_a = stack.enter_context(accept(listener))
        # The test driver limits the tunnel socket's send buffer to 8 KiB.
        # Keep this download blocked until a second and third relay finish.
        data = bytes(range(256)) * 2049
        sender = stack.enter_context(ThreadPoolExecutor(max_workers=1))
        download = sender.submit(send_final, target_a, data)
        assert select.select([a], [], [], TIMEOUT)[0]
        a.sendall(b"upload while blocked")
        assert exact(target_a, 20) == b"upload while blocked"

        b = stack.enter_context(connect(remote))
        target_b = stack.enter_context(accept(listener))
        c = stack.enter_context(connect(socks))
        c.sendall(HELLO + request(port, b"127.0.0.1") + b"pipelined")
        assert exact(c, 2) == b"\x05\x00"
        reply(c, 0)
        target_c = stack.enter_context(accept(listener))
        assert exact(target_c, 9) == b"pipelined"

        with connect(unavailable) as rejected:
            closed(rejected)
        invalid(socks, port, denied_port)
        assert not select.select([listener], [], [], 0)[0]
        exchange(c, target_c, bytes(range(255)) * 1800, b"socks reply")
        exchange(b, target_b, b"remote request", b"\xff\x00remote reply")
        # Remote FIN first. Deliver every byte before exposing the EOF,
        # while permitting uploads after the local reader observes it.
        assert exact(a, len(data)) == data and a.recv(1) == b""
        download.result()
        a.sendall(b"after fin")
        a.shutdown(socket.SHUT_WR)
        assert exact(target_a, 9) == b"after fin" and target_a.recv(1) == b""
        partial.sendall(HELLO[1:])
        assert exact(partial, 2) == b"\x05\x00"
        for byte in request(port):
            partial.sendall(bytes((byte,)))
        reply(partial, 0)
        with accept(listener) as target:
            exchange(partial, target, b"fragmented", b"working")

    # A reset must abort this channel without terminating the dispatcher.
    with connect(local) as client, accept(listener) as peer:
        client.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        client.close()
        closed(peer)

    # Reuse both listeners and recycle more than one full channel table.
    for i in range(34):
        with connect((local, remote)[i % 2]) as client, accept(listener) as peer:
            exchange(client, peer, bytes((i,)), bytes((i + 1,)))

    # Each successful greeting occupies one of 24 client slots. An excess
    # client is refused while the established clients still make progress.
    with ExitStack() as stack:
        clients = [stack.enter_context(connect(socks)) for _ in range(24)]
        for client in clients:
            negotiate(client)
        for endpoint in (local, remote):
            with connect(endpoint) as excess:
                closed(excess)
        # Turn all 24 into live channels. Make the first application byte
        # identify its sender, then respond in reverse target-accept order.
        for i, client in enumerate(clients):
            client.sendall(request(port) + bytes((i,)))
        targets = [stack.enter_context(accept(listener)) for _ in clients]
        for client in clients:
            reply(client, 0)
            client.shutdown(socket.SHUT_WR)
        for target in reversed(targets):
            sent = exact(target, 1)
            assert target.recv(1) == b""
            send_final(target, sent + b"ok")
        for i, client in enumerate(clients):
            assert exact(client, 3) == bytes((i,)) + b"ok" and client.recv(1) == b""


def denied(ports, target_port):
    local, socks = ports
    for _ in range(2):
        with connect(local) as client:
            closed(client)
        with connect(socks) as client:
            negotiate(client)
            client.sendall(request(target_port))
            reply(client, 5)
            closed(client)


@contextmanager
def forwarder(binary, peer, target, refused, allow):
    args = [binary, str(peer.port), peer.known, peer.user, peer.client,
            str(target), str(refused), "allow" if allow else "deny"]
    with subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          bufsize=0, env={"PATH": ""}) as proc:
        try:
            ports = []
            for _ in range(4 if allow else 2):
                assert select.select([proc.stdout], [], [], TIMEOUT)[0], proc.poll()
                line = proc.stdout.readline()
                assert line, proc.wait(timeout=TIMEOUT)
                ports.append(int(line))
            yield ports
            proc.terminate()
            status = proc.wait(timeout=TIMEOUT)
            assert status == 0, status
        finally:
            if proc.poll() is None:
                proc.kill()


def exercise(binary):
    with temporary_peer() as peer, socket.socket() as listener, socket.socket() as bound:
        listener.bind((LOOPBACK, 0))
        listener.settimeout(TIMEOUT)
        listener.listen()
        bound.bind((LOOPBACK, 0))  # deliberately no listen()
        target, refused = listener.getsockname()[1], bound.getsockname()[1]
        with peer.server(forward_port=target, allow_remote=True):
            with forwarder(binary, peer, target, refused, True) as ports:
                concurrent(ports, listener, refused)
        with peer.server():
            with forwarder(binary, peer, target, refused, False) as ports:
                denied(ports, target)
        assert not select.select([listener], [], [], 0)[0]


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="ssh-tunnels-") as directory:
        for pipeline in ("ir", "direct"):
            binary = Path(directory) / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline,
                            ROOT / "tests/ssh/tunnels.flex", "-o", binary],
                           env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            if shutil.which("readelf"):
                headers = subprocess.check_output(["readelf", "-l", binary])
                assert b"INTERP" not in headers and b"DYNAMIC" not in headers
            exercise(binary)
            print(f"Passed persistent local, remote and SOCKS5 forwarding ({pipeline})")


if __name__ == "__main__":
    main()
