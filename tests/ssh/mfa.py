"""Offline SSH userauth wire, cancellation and private-PTY tests.

The Flexscript test executable handles transport on a Unix socketpair.
Python independently constructs and checks RFC 4252/4256 payloads. There
is no SSH daemon, system account, user configuration or external network.
"""
import base64
from contextlib import contextmanager, ExitStack
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import termios
import time


ROOT = Path(__file__).resolve().parents[2]
ENV = {"PATH": ""}
SEED = bytes.fromhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
PUBLIC = bytes.fromhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
ED = b"ssh-ed25519"


def word(n):
    return struct.pack(">I", n)


def field(data):
    return word(len(data)) + data


KEY = field(ED) + field(PUBLIC)
SERVICE = field(b"ssh-userauth")
REQUEST = b"\x32" + field(b"fixture") + field(b"ssh-connection")
PASSWORD = REQUEST + field(b"password") + b"\0" + field(b"fixture password")
INTERACTIVE = REQUEST + field(b"keyboard-interactive") + word(0) * 2
SUCCESS = b"\x34"
PARTIAL = b"\x33" + field(b"publickey,keyboard-interactive,password") + b"\1"
BANNER = b"\x35" + field(b"never display this\x1b[2J") + field(b"en")


def challenge(*prompts, name=b"", instruction=b"", language=b""):
    header = field(name) + field(instruction) + field(language) + word(len(prompts))
    return b"\x3c" + header + b"".join(field(text) + bytes([echo]) for text, echo in prompts)


def response(*answers):
    return b"\x3d" + word(len(answers)) + b"".join(map(field, answers))


def identity(path):
    # RFC 8032 test vector in an unencrypted one-key OpenSSH envelope.
    inner = word(42) * 2 + KEY + field(SEED + PUBLIC) + field(b"")
    inner += bytes(range(1, (-len(inner)) % 8 + 1))
    blob = (b"openssh-key-v1\0" + field(b"none") * 2 + field(b"") +
            word(1) + field(KEY) + field(inner))
    path.write_bytes(b"-----BEGIN OPENSSH PRIVATE KEY-----\n" +
                     base64.encodebytes(blob) + b"-----END OPENSSH PRIVATE KEY-----\n")
    path.chmod(0o600)
    return path


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def read_exact(fd, length):
    end = time.monotonic() + 6
    data = bytearray()
    while len(data) < length:
        if not select.select([fd], [], [], max(0, end - time.monotonic()))[0]:
            raise TimeoutError("local fixture read")
        part = os.read(fd, length - len(data))
        check(part, "early EOF on local fixture stream")
        data.extend(part)
    return bytes(data)


def write_all(fd, data):
    while data:
        if not select.select([], [fd], [], 6)[1]:
            raise TimeoutError("local fixture write")
        n = os.write(fd, data[:4096])
        check(n > 0, "short fixture write")
        data = data[n:]


@contextmanager
def redirected(data):
    # A missing controlling terminal can make the child exit before the
    # parent gets a chance to write. Preload stdin and check it stays unread.
    reader, writer = os.pipe()
    with os.fdopen(reader, "rb", buffering=0) as source:
        with os.fdopen(writer, "wb", buffering=0) as target:
            write_all(target.fileno(), data)
        yield source
        check(source.read() == data, "TTY-only prompt consumed redirected input")


@contextmanager
def process(args, *, inherited=(), terminal=None, stdin=subprocess.PIPE):
    options = {"start_new_session": True}
    if terminal:
        inherited += (terminal.slave,)
        options = {"preexec_fn": terminal.control}
    with subprocess.Popen(args, stdin=stdin, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, pass_fds=inherited, bufsize=0,
                          env=ENV, **options) as child:
        try:
            yield child
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(3)


class Terminal:
    def __init__(self):
        self.master, self.slave = pty.openpty()
        self.original = termios.tcgetattr(self.slave)

    def control(self):
        os.setsid()
        fcntl.ioctl(self.slave, termios.TIOCSCTTY, 0)

    def close(self):
        os.close(self.master)
        os.close(self.slave)

    def expect(self, data):
        check(read_exact(self.master, len(data)) == data, "unexpected terminal output or echo")
        mode = termios.tcgetattr(self.slave)
        check(not mode[3] & (termios.ECHO | termios.ECHONL | termios.ICANON), "visible secret input")

    def restored(self):
        check(termios.tcgetattr(self.slave) == self.original, "terminal attributes not restored")
        while select.select([self.master], [], [], 0)[0]:
            check(not os.read(self.master, 4096).strip(b"\r\n"), "secret or garbage in terminal output")


class Peer:
    def __init__(self, process):
        self.child = process
        self.reader = process.stdout.fileno()
        self.writer = process.stdin.fileno()

    def send(self, packet):
        write_all(self.writer, field(packet))

    def receive(self):
        write_all(self.writer, word(0))
        length, = struct.unpack(">I", read_exact(self.reader, 4))
        return read_exact(self.reader, length)

    def expect(self, payload):
        check(self.receive() == payload, "wrong SSH userauth payload")

    def signed(self):
        payload = self.receive()
        prefix = REQUEST + field(b"publickey") + b"\1" + field(ED) + field(KEY)
        check(len(payload) == len(prefix) + 87 and payload.startswith(
            prefix + word(83) + field(ED) + word(64)), "wrong signed request layout")
        write_all(self.writer, word(0xfffffffe))
        check(read_exact(self.reader, 1) == b"Y", "invalid Ed25519 signature")

    def close(self):
        write_all(self.writer, word(0xffffffff))
        check(self.child.wait(5) == 0, "unexpected peer exit")


@contextmanager
def session(program, key, mode, *, tty=False, timeout=3000, stdin=subprocess.PIPE):
    with ExitStack() as stack:
        terminal = Terminal() if tty else None
        if tty:
            stack.callback(terminal.close)
        a, b = socket.socketpair()
        with a, b:
            server = stack.enter_context(process([program, "peer", str(a.fileno())],
                                                 inherited=(a.fileno(),)))
            client = stack.enter_context(process(
                [program, mode, str(b.fileno()), str(timeout), key],
                inherited=(b.fileno(),), terminal=terminal, stdin=stdin))
        peer = Peer(server)
        peer.expect(b"\x05" + SERVICE)
        peer.send(b"\x06" + SERVICE)
        if mode.startswith("key"):
            if mode == "key-query":
                offered = field(ED) + field(KEY)
                peer.expect(REQUEST + field(b"publickey") + b"\0" + offered)
                peer.send(b"\x3c" + offered)
            peer.signed()
        elif mode.startswith("password"):
            if mode.endswith("-tty"):
                terminal.expect(b"SSH password: ")
                write_all(terminal.master, b"fixture password\r")
            peer.expect(PASSWORD)
            if tty:
                terminal.restored()
        else:
            peer.expect(INTERACTIVE)
        yield peer, client, terminal
        peer.close()


def finish(client, success, *, terminal=None, output=b""):
    status = client.wait(6)
    check(status == int(not success), f"unexpected client status {status}")
    check(client.stdout.read() == output and not client.stderr.read(), "unexpected client output")
    if terminal:
        terminal.restored()


def reject(peer, client, **kwargs):
    finish(client, False, **kwargs)
    peer.expect(b"")  # EOF, no retry or unsolicited answer.


def test_secret(program):
    with redirected(b"fixture!\n") as source:
        with process([program, "secret", "1500"], stdin=source) as child:
            finish(child, False)
    cases = [(b"fixture!\r", 18), (b"\n", 10), (b"fiii\x7f\x08x\n", 13),
             (b"junk\x15fix\n", 13), ("f字".encode() + b"\x7fi\n", 12),
             (b"fixture!!\n", 1), (b"fix\x03", 1), (b"fix\x04", 1),
             (b"fix\x1b", 1), (b"fix\x1a", 1), (b"fix\0", 1), (None, 1)]
    cases += [(sig, 1) for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT,
                                  signal.SIGPIPE, signal.SIGTERM, signal.SIGTSTP,
                                  signal.SIGTTIN, signal.SIGTTOU)]
    for action, expected in cases:
        with ExitStack() as stack:
            term = Terminal()
            stack.callback(term.close)
            timeout = "180" if action is None else "2000"
            child = stack.enter_context(process([program, "secret", timeout], terminal=term))
            term.expect(b"Test PIN: ")
            if isinstance(action, bytes):
                write_all(term.master, action)
            else:
                write_all(term.master, b"fix")
                if action:
                    child.send_signal(action)
            status = child.wait(4)
            check(status == expected, f"secret reader status {status}, expected {expected}")
            term.restored()
            check(not child.stdout.read() and not child.stderr.read(), "secret written to standard streams")


def test_success(program, key):
    # Plain and opt-in methods must both accept an immediate final success.
    for mode in ("key", "key-query", "key-mfa", "password", "password-tty", "password-mfa",
                 "password-mfa-fd", "interactive-fd"):
        with session(program, key, mode, tty=mode.endswith("-tty")) as (peer, client, term):
            peer.send(BANNER)
            peer.send(SUCCESS)
            finish(client, True, terminal=term)

    for mode in ("key-mfa-fd", "password-mfa-fd", "interactive-fd"):
        with session(program, key, mode) as (peer, client, _):
            if mode != "interactive-fd":
                peer.send(PARTIAL)
                peer.expect(INTERACTIVE)
            peer.send(BANNER)
            peer.send(challenge(instruction=b"Approve on phone"))
            peer.expect(response())
            peer.send(challenge((b"Code:\x1b[2J", 0), (b"Name:\r\n", 1),
                                name=b"MFA\0\x7f", language=b"en", instruction=b"one\x9btwo"))
            write_all(client.stdin.fileno(), b"012345\r\nanswer\n")
            peer.expect(response(b"012345", b"answer"))
            peer.send(challenge((b"", 0)))
            client.stdin.write(b"\n")
            peer.expect(response(b""))
            peer.send(SUCCESS)
            finish(client, True, output=(
                b"instruction Approve on phone\nprompts 0\n"
                b"name MFA??\ninstruction one?two\nprompts 2\n"
                b"prompt 0 Code:?[2J\nprompt 1 Name:??\nprompts 1\nprompt 0 \n"))

    for mode in ("key-mfa", "key-query", "password-mfa", "password-mfa-tty", "interactive"):
        with session(program, key, mode, tty=True) as (peer, client, term):
            if mode != "interactive":
                peer.send(PARTIAL)
                peer.expect(INTERACTIVE)
            peer.send(challenge(name=b"Duo", instruction=b"Push\napproval"))
            peer.expect(response())
            peer.send(challenge((b"Code: ", 0), (b"Next: ", 1)))
            term.expect(b"SSH name: Duo\r\nSSH instruction: Push?approval\r\nSSH prompt: Code: ")
            write_all(term.master, b"012345\r")
            term.expect(b"\r\nSSH prompt: Next: ")
            write_all(term.master, b"hidden\n")
            peer.expect(response(b"012345", b"hidden"))
            peer.send(SUCCESS)
            finish(client, True, terminal=term)


def test_rejection(program, key):
    for mode in ("key", "password"):
        with session(program, key, mode) as (peer, client, _):
            peer.send(PARTIAL)
            reject(peer, client)
    bad_replies = [
        SUCCESS + b"\0", PARTIAL[:-1] + b"\0", PARTIAL[:-1] + b"\2", PARTIAL[:-1],
        PARTIAL + b"\0", b"\x33" + field(b"keyboard-interactive-more") + b"\1",
        b"\x33" + field(b"keyboard-interactive,") + b"\1",
        b"\x33" + field(b"password,keyboard-interactive,not valid") + b"\1",
        b"\x33" + field(b"publickey,password") + b"\1", BANNER[:-1], BANNER + b"\0",
        b"\x3c" + field(b"change password") + field(b"en"),
    ]
    for reply in bad_replies:
        with session(program, key, "password-mfa-fd") as (peer, client, _):
            peer.send(reply)
            reject(peer, client)
    valid = challenge((b"first", 0), (b"second", 1))
    for bad in (PARTIAL, valid[:-1], valid + b"\0", valid[:-1] + b"\2",
                b"\x3c" + word(0xffffffff), challenge(*[(b"x", 0)] * 9),
                challenge((b"x" * 1025, 0)), challenge(name=b"x" * 257),
                challenge(instruction=b"x" * 4097), challenge(language=b"x" * 65)):
        with session(program, key, "interactive-fd") as (peer, client, _):
            peer.send(bad)
            reject(peer, client)
    with session(program, key, "interactive-fd") as (peer, client, _):
        for _ in range(16):
            peer.send(challenge())
            peer.expect(response())
        peer.send(challenge())
        reject(peer, client, output=b"prompts 0\n" * 16)
    with session(program, key, "password") as (peer, client, _):
        for _ in range(16):
            peer.send(BANNER)
        reject(peer, client)


def test_local_input(program, key):
    prompt = challenge((b"OTP", 0))
    text = b"prompts 1\nprompt 0 OTP\n"
    for answer in (b"truncated", b"cancel\x03", b"bad\0line\n", b"x" * 4097 + b"\n"):
        with session(program, key, "interactive-fd") as (peer, client, _):
            peer.send(prompt)
            write_all(client.stdin.fileno(), answer)
            client.stdin.close()
            reject(peer, client, output=text)
    with session(program, key, "interactive-fd") as (peer, client, _):
        peer.send(prompt)
        write_all(client.stdin.fileno(), b"x" * 4096 + b"\n")
        peer.expect(response(b"x" * 4096))
        peer.send(SUCCESS)
        finish(client, True, output=text)
    with session(program, key, "interactive-fd", timeout=6000) as (peer, client, _):
        answers = [bytes([ord("a") + i]) * 4096 for i in range(8)]
        peer.send(challenge(*[(b"OTP", 0)] * 8))
        write_all(client.stdin.fileno(), b"".join(answer + b"\n" for answer in answers))
        peer.expect(response(*answers))
        peer.send(SUCCESS)
        finish(client, True, output=b"prompts 8\n" + b"prompt 0 OTP\n" * 8)
    with session(program, key, "interactive-fd", timeout=400) as (peer, client, _):
        start = time.monotonic()
        peer.send(prompt)
        write_all(client.stdin.fileno(), b"partial")
        reject(peer, client, output=text)
        check(.20 < time.monotonic() - start < 2, "stalled input exceeded authentication budget")
    with session(program, key, "interactive", tty=True) as (peer, client, term):
        peer.send(prompt)
        term.expect(b"SSH prompt: OTP")
        write_all(term.master, b"cancel\x03")
        reject(peer, client, terminal=term)
    with redirected(b"not a tty\n") as source:
        with session(program, key, "interactive", stdin=source) as (peer, client, _):
            peer.send(prompt)
            reject(peer, client)
    with session(program, key, "interactive-fd") as (peer, client, _):
        client.stdout.close()
        peer.send(prompt)
        check(client.wait(3) == 1, "closed prompt output caused an uncaught SIGPIPE")
        peer.expect(b"")
    with session(program, key, "interactive-fd", timeout=500) as (peer, client, _):
        # A large write to a pipe that was writable at poll time may
        # still block. Leave the entire one-page pipe unread until exit.
        fcntl.fcntl(client.stdout, fcntl.F_SETPIPE_SZ, 4096)
        peer.send(challenge((b"OTP", 0), instruction=b"X" * 4096))
        check(client.wait(3) == 1, "blocked prompt write did not expire")
        prefix = client.stdout.read()
        check(prefix and (b"instruction " + b"X" * 4096 + b"\n").startswith(prefix),
              "unexpected partial prompt write")
        peer.expect(b"")
    with session(program, key, "interactive-fd", timeout=1500) as (peer, client, _):
        # The second challenge must inherit the original deadline.
        start = time.monotonic()
        peer.send(challenge())
        peer.expect(response())
        check(read_exact(client.stdout.fileno(), 10) == b"prompts 0\n", "missing push record")
        check(not select.select([client.stdout], [], [], .85)[0], "early end of push wait")
        peer.send(prompt)
        reject(peer, client, output=text)
        check(.95 < time.monotonic() - start < 2.15, "each round got a fresh deadline")


def main():
    compiler = sys.argv[1]
    scratch = ROOT / "build/fido-mfa"
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as directory:
        tmp = Path(directory)
        key = identity(tmp / "fixture")
        for pipeline in ("direct", "ir"):
            program = tmp / f"mfa-{pipeline}"
            subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/mfa.flex",
                            "-o", program], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")},
                           check=True, timeout=90)
            test_secret(program)
            test_success(program, key)
            test_rejection(program, key)
            test_local_input(program, key)
            print(f"SSH MFA wire, terminal, signal and deadline tests passed ({pipeline})")


if __name__ == "__main__":
    main()
