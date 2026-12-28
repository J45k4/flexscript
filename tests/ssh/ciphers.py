"""Check the expanded SSH keys and each packet cipher against independent peers."""

from hashlib import sha256
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile

from fixture import temporary_peer, trust
from interop import line, stop
from transcript import field, reference


ROOT = Path(__file__).resolve().parents[2]
NATIVE = {"PATH": ""}
OPENSSH = {"PATH": "/usr/sbin:/usr/bin:/bin", "LANG": "C"}
CIPHERS = ("chacha20-poly1305@openssh.com", "aes256-gcm@openssh.com", "aes128-gcm@openssh.com")
REJECT = "aes128-ctr"
DATA = bytes(range(256)) * 769 + b"\x00last\xff"


def expanded_keys(binary):
    # Same 256 role, epoch, leading-zero count and sign combinations as
    # transcript.py. Calculate the second digest separately for C and D.
    actual = subprocess.check_output([binary, "emit", "expanded"], env=NATIVE, timeout=10)
    expected = bytearray()
    for i in range(256):
        zeros, high = (i >> 1) & 31, i & 1
        record = reference(i >> 7, (i >> 6) & 1, zeros, high)
        secret = bytes(j + 1 + high * 128 for j in range(zeros, 32))
        mpint = field((b"\x00" if high else b"") + secret)
        for offset in (128, 160):
            first = record[offset:offset+32]
            expected += first + sha256(mpint + record[:32] + first).digest()
    if actual != expected:
        raise AssertionError("incorrect 64-byte client or server key")


def check(log, cipher, output, client, server):
    if cipher == REJECT:
        if client != 255 or server not in (1, 255) or output or b"no matching cipher found" not in log:
            raise AssertionError(("expected an incompatible cipher", client, server, log[-1200:]))
        if b"SSH2_MSG_NEWKEYS sent" in log:
            raise AssertionError("incompatible algorithms reached NEWKEYS")
        return
    if output != DATA or client or server:
        raise AssertionError((cipher, client, server, len(output), log[-2000:]))
    # Observe the independent peer's actual selections and NEWKEYS,
    # including a completed rekey after the initial exchange.
    for direction in (b"client->server", b"server->client"):
        label = b"kex: " + direction + b" cipher: "
        choices = [entry.split(label, 1)[1].split()[0] for entry in log.splitlines() if label in entry]
        if len(choices) < 2 or set(choices) != {cipher.encode()}:
            raise AssertionError((direction, cipher, choices, log[-1200:]))
    for event in (b"SSH2_MSG_NEWKEYS sent", b"SSH2_MSG_NEWKEYS received"):
        if log.count(event) < 2:
            raise AssertionError((event, log[-1200:]))


def native_client(binary, f, sshd, cipher):
    # sshd -i serves just the accepted loopback socket. No system
    # configuration, daemon listener, agent or peer-selected command.
    args = [sshd, "-i", "-e", "-f", "/dev/null", "-h", f.host]
    for option in (f"Ciphers={cipher}", "RekeyLimit=32K", "LogLevel=DEBUG2", "UsePAM=no",
                   "KbdInteractiveAuthentication=no", "PasswordAuthentication=no",
                   "AuthenticationMethods=publickey", "PermitRootLogin=no", f"AllowUsers={f.user}",
                   f"AuthorizedKeysFile={f.client}.pub", "StrictModes=no", "PermitUserRC=no",
                   "PermitUserEnvironment=no", "DisableForwarding=yes", "UseDNS=no",
                   "ForceCommand=/bin/cat"):
        args += ["-o", option]
    with socket.socket() as listener, tempfile.TemporaryFile() as log:
        listener.bind((f.address, 0))
        listener.listen(1)
        listener.settimeout(10)
        port = listener.getsockname()[1]
        trust(f.known, f.address, port, f.host.with_suffix(".pub"))
        command = [binary, f.address, str(port), f.known, f.user, "key", f.client, "exec", "cat"]
        with subprocess.Popen(command, env=NATIVE, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE) as client:
            try:
                with listener.accept()[0] as conn:
                    listener.close()
                    with subprocess.Popen(args, cwd=f.dir, env=OPENSSH, stdin=conn, stdout=conn,
                                          stderr=log) as server:
                        conn.close()
                        try:
                            out, err = client.communicate(DATA if cipher != REJECT else b"", timeout=30)
                            code = server.wait(10)
                            log.seek(0)
                            messages = log.read()
                            # In inetd mode sshd may propagate its session
                            # child's 255 on a normal SSH_DISCONNECT_BY_APPLICATION.
                            if code == 255 and b":11: Application closed" in messages:
                                code = 0
                            check(messages, cipher, out, client.returncode, code)
                            if cipher != REJECT and err:
                                raise AssertionError(("native client", err))
                        finally:
                            stop(server)
            finally:
                stop(client)


def native_server(binary, f, cipher):
    command = [binary, "0", f.host, f.user, f.client.with_suffix(".pub")]
    with subprocess.Popen(command, env=NATIVE, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as server:
        try:
            port = int(line(server.stdout))
            trust(f.known, f.address, port, f.host.with_suffix(".pub"))
            args = ["ssh", "-vv", "-F", "/dev/null", "-T", "-c", cipher, "-p", str(port),
                    "-o", "RekeyLimit=32K", "-o", "IdentityAgent=none", "-o", "IdentitiesOnly=yes",
                    "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                    "-o", f"UserKnownHostsFile={f.known}", "-o", "GlobalKnownHostsFile=/dev/null",
                    "-i", f.client, f.user + "@" + f.address, "echo"]
            result = subprocess.run(args, env=OPENSSH, input=DATA if cipher != REJECT else b"",
                                    timeout=30, capture_output=True)
            code = server.wait(10)
            check(result.stderr, cipher, result.stdout, result.returncode, code)
            errors = server.stderr.read()
            if cipher != REJECT and errors:
                raise AssertionError(("native server", errors))
        finally:
            stop(server)


def main():
    if os.getuid() == 0:
        raise RuntimeError("Run cipher interoperability tests as an unprivileged user")
    sshd = next((p for p in ("/usr/sbin/sshd", "/usr/bin/sshd") if os.access(p, os.X_OK)), None)
    if not sshd:
        raise RuntimeError("The OpenSSH server is required for cipher interoperability tests")
    with tempfile.TemporaryDirectory() as directory:
        for pipeline in ("ir", "direct"):
            tmp = Path(directory)
            for source, target in (("tests/kex", "kex"), ("examples/client", "client"),
                                   ("examples/echo-server", "server")):
                subprocess.run([sys.argv[1], "--native-pipeline", pipeline,
                                ROOT / "libs/ssh" / (source + ".flex"), "-o", tmp / target],
                               env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            expanded_keys(tmp / "kex")
            with temporary_peer() as f:
                for cipher in (*CIPHERS, REJECT):
                    native_client(tmp / "client", f, sshd, cipher)
                    native_server(tmp / "server", f, cipher)
                    result = "rejected" if cipher == REJECT else "rekeyed"
                    print(f"OpenSSH {cipher} {result} in both roles ({pipeline})", flush=True)


if __name__ == "__main__":
    main()
