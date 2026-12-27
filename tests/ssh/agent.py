"""Offline agent interop and failure cases. Only disposable sockets and keys."""
import base64
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
import hashlib
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
ED = b"ssh-ed25519"


def word(n):
    return struct.pack(">I", n)


def field(data):
    return word(len(data)) + data


def blob(pub):
    return field(ED) + field(pub)


def call(peer, path, *, index=0, pub=None, msg=b"", ms=3000, fail=False):
    command = word(index) + word(ms)
    if pub is not None:
        command = word(0xffffffff) + word(ms) + word(len(msg)) + pub + msg
    result = subprocess.run([peer, path], input=command, env={"PATH": ""}, timeout=6,
                            stdout=subprocess.PIPE, check=True).stdout
    size = 32 if pub is None else 64
    if fail:
        if result != b"\0" + b"\xa5" * size:
            raise AssertionError("expected rejection with an unchanged destination")
    elif len(result) != size + 1 or result[0] != 1:
        raise AssertionError(f"agent request failed (index={index}, signing={pub is not None}, n={len(msg)})")
    return result[1:]


@contextmanager
def temporary_agent(tmp, env):
    path = tmp / "agent"
    # Foreground process owned by this test. Never inherit SSH_AUTH_SOCK,
    # SSH_AGENT_PID, askpass settings, a user home or a controlling terminal.
    with subprocess.Popen(["ssh-agent", "-D", "-a", path], env=env, start_new_session=True,
                          stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as agent:
        try:
            end = time.monotonic() + 5
            while not path.is_socket():
                if agent.poll() is not None or time.monotonic() >= end:
                    raise RuntimeError("private ssh-agent did not start")
                time.sleep(0.01)
            keys = []
            for i, kind in enumerate(("ecdsa", "ed25519", "ed25519")):
                key = tmp / f"key-{i}"
                subprocess.run(["ssh-keygen", "-q", "-t", kind, "-N", "", "-C", f"test {i}", "-f", key],
                               env=env, stdin=subprocess.DEVNULL, check=True, timeout=10)
                subprocess.run(["ssh-add", "-q", key], env={**env, "SSH_AUTH_SOCK": str(path)},
                               stdin=subprocess.DEVNULL, check=True, timeout=10)
                if kind == "ed25519":
                    encoded = base64.b64decode(key.with_suffix(".pub").read_bytes().split()[1])
                    pub = encoded[-32:]
                    if encoded != blob(pub):
                        raise AssertionError("unexpected generated key encoding")
                    keys.append(pub)
            yield path, keys
        finally:
            agent.terminate()
            try:
                agent.wait(timeout=3)
            except subprocess.TimeoutExpired:
                agent.kill()


def openssh(peer, path, keys, tmp, env):
    # Wrap the native raw signature in SSHSIG format for an independent
    # OpenSSH verification of the bytes exported by the client.
    message = b"Flexscript\0agent\xff\n"
    fields = field(b"test") + field(b"") + field(b"sha512")
    signed = b"SSHSIG" + fields + field(hashlib.sha512(message).digest())
    for i, pub in enumerate(keys):
        if call(peer, path, index=i) != pub:
            raise AssertionError("wrong identity after skipping the ECDSA key")
        sig = call(peer, path, pub=pub, msg=signed)
        wire = b"SSHSIG" + word(1) + field(blob(pub)) + fields + field(field(ED) + field(sig))
        armor = tmp / "test.sig"
        armor.write_bytes(b"-----BEGIN SSH SIGNATURE-----\n" + base64.encodebytes(wire)
                          + b"-----END SSH SIGNATURE-----\n")
        subprocess.run(["ssh-keygen", "-Y", "check-novalidate", "-n", "test", "-s", armor],
                       env=env, input=message, capture_output=True, check=True, timeout=5)
    call(peer, path, index=len(keys), fail=True)
    call(peer, path, pub=keys[0], msg=b"")
    call(peer, path, pub=keys[1], msg=bytes(range(256)) * 1023 + bytes(range(192)))
    # Valid public key from RFC 8032 test 1, absent from this fresh agent.
    missing = bytes.fromhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
    call(peer, path, pub=missing, fail=True)
    return signed, sig


def scripted(peer, tmp, keys, msg, sig):
    # Exercise the longest Linux pathname, fragmented I/O, explicit reply
    # lengths and a misbehaving peer. No key material reaches another host.
    path = str(tmp) + "/" + "s" * (106 - len(os.fsencode(tmp)))
    pub = keys[1]
    sign = {"pub": pub, "msg": msg}
    entry = field(blob(pub)) + field(b"comment\0bytes")
    identities = b"\x0c" + word(1) + entry
    reply = b"\x0e" + field(field(ED) + field(sig))
    with socket.socket(socket.AF_UNIX) as server, ThreadPoolExecutor(max_workers=1) as pool:
        server.bind(path)
        server.listen(1)
        server.settimeout(4)

        def exchange(response, *, delay=0, **options):
            request = b"\x0b"
            if "pub" in options:
                request = b"\x0d" + field(blob(options["pub"])) + field(options["msg"]) + word(0)
            result = pool.submit(call, peer, path, **options)
            conn, _ = server.accept()
            with conn:
                conn.settimeout(3)
                expected = field(request)
                got = bytearray()
                while len(got) < len(expected):
                    part = conn.recv(len(expected) - len(got))
                    if not part:
                        raise AssertionError("truncated agent request")
                    got.extend(part)
                if got != expected:
                    raise AssertionError("agent request differs from the expected wire bytes")
                if delay:
                    for byte in response:
                        try:
                            conn.sendall(bytes([byte]))
                        except (BrokenPipeError, ConnectionResetError):
                            if not options.get("fail"):
                                raise
                            break
                        time.sleep(delay)
                else:
                    conn.sendall(response)
            return result.result()

        if exchange(field(identities), delay=0.001) != pub:
            raise AssertionError("fragmented identity reply")
        if exchange(field(reply), delay=0.001, **sign) != sig:
            raise AssertionError("fragmented signature reply")
        maximal = b"\x0c" + word(1) + field(blob(pub)) + field(bytes(262080))
        if len(maximal) != 262144 or exchange(field(maximal)) != pub:
            raise AssertionError("maximum identity frame")
        if exchange(field(b"\x0c" + word(2048) + entry * 2048), index=2047) != pub:
            raise AssertionError("last identity in a full list")
        exchange(field(b"\x0c" + word(2049) + entry * 2049), fail=True)
        for invalid in (b"", b"\0\0", word(0), word(262145), word(0xffffffff), field(b"\x05"),
                        field(b"\x0c" + word(0)), field(identities)[:-1], field(identities + b"\0"),
                        field(b"\x0c" + word(2) + entry + word(0xffffffff)),
                        field(b"\x0c" + word(1) + field(blob(pub) + b"\0") + field(b"")),
                        field(b"\x0c" + word(1) + field(blob(bytes(32))) + field(b""))):
            exchange(invalid, fail=True)
        for invalid in (field(b"\x05"), field(reply[:-1]), field(reply + b"\0"), field(reply)[:-1],
                        field(reply.replace(ED, b"ssh-ed25518")), field(reply[:-1] + bytes([reply[-1] ^ 1]))):
            exchange(invalid, fail=True, **sign)
        exchange(field(reply), fail=True, pub=keys[0], msg=msg)
        exchange(field(reply), fail=True, pub=pub, msg=msg + b"\0")
        # A fresh timeout per byte would wrongly accept this reply.
        exchange(field(identities), delay=0.01, ms=100, fail=True)
    call(peer, tmp / "missing", fail=True)


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    with tempfile.TemporaryDirectory(prefix="flex-agent-", dir="/tmp") as name:
        tmp = Path(name)
        env = {"HOME": name, "PATH": os.defpath, "LC_ALL": "C", "SSH_ASKPASS_REQUIRE": "never"}
        with temporary_agent(tmp, env) as (path, keys):
            for pipeline in ("ir", "direct"):
                peer = tmp / pipeline
                subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/agent.flex",
                                "-o", peer], env={**env, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
                test = tmp / f"mock-{pipeline}"
                test.mkdir()
                msg, sig = openssh(peer, path, keys, tmp, env)
                scripted(peer, test, keys, msg, sig)
                print(f"Passed isolated OpenSSH and scripted agent tests ({pipeline})")


if __name__ == "__main__":
    main()
