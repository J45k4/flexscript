"""Offline SSH configuration comparisons, ownership policy and native bounds."""
import fnmatch
import hashlib
import os
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "libs/ssh/tests/config.flex"
FIELDS = ("host", "user", "port", "known", "ask", "batch", "timeout",
          "interval", "count", "jump", "control")


def openssh(path, alias, options):
    """Only call ssh -G on a fixed, self-contained, non-executing fixture."""
    argv = [shutil.which("ssh"), "-G", "-F", path]
    for option in options:
        argv.extend(("-o", option))
    out = subprocess.run([*argv, alias], env={"LC_ALL": "C", "PATH": ""},
                         stdin=subprocess.DEVNULL, capture_output=True, text=True,
                         timeout=5, check=True).stdout
    fields = [line.split(" ", 1) for line in out.splitlines() if " " in line]
    values = dict(fields)
    batch = int(values["batchmode"] == "yes")
    return dict(host=values["hostname"], user=values["user"], port=int(values["port"]),
                known=values["userknownhostsfile"],
                ask=int(values["stricthostkeychecking"] == "ask" and not batch),
                batch=batch, timeout=1000 * int(values["connecttimeout"]),
                interval=1000 * int(values["serveraliveinterval"]),
                count=int(values["serveralivecountmax"]), jump=values.get("proxyjump", ""),
                control=values.get("controlpath", ""),
                identities=[v for k, v in fields if k == "identityfile"])


def exercise(peer, tmp):
    home = tmp / "local %h"
    home.mkdir(mode=0o700)
    ssh = home / ".ssh"
    default = ssh / "config"
    fixture = tmp / "config"
    marker = tmp / "should-not-exist"
    count = 0

    def check(*options, path="none", alias="Host", ok=True, **changes):
        nonlocal count
        # Neither the environment nor any shell executable is needed.
        args = [peer, home, "local", alias, path, *options]
        result = subprocess.run(args, cwd=tmp, env={"PATH": "", "HOME": "/wrong"},
                                stdin=subprocess.DEVNULL, capture_output=True, timeout=5)
        expected = dict(host=alias.lower(), user="local", port=22, known=str(ssh / "known_hosts"),
                        ask=1, batch=0, timeout=15000, interval=0, count=3,
                        jump="", control="", identities=[])
        expected.update(changes)
        fields = [str(expected[k]) for k in FIELDS] + expected["identities"]
        want = b"".join(os.fsencode(value) + b"\0" for value in fields) if ok else b""
        if (result.returncode != int(not ok) or result.stdout != want
                or result.stderr or marker.exists()):
            raise AssertionError(f"{peer.name} case {count} {str(args[3:])[:200]}, "
                                 f"expected {int(not ok)} {want[:400]!r}, got {result.returncode} "
                                 f"{result.stdout[:400]!r} {result.stderr[:100]!r}")
        count += 1

    def file(data, *options, mode=0o600, **kw):
        if fixture.exists():
            fixture.chmod(0o600)
        fixture.write_bytes(data if isinstance(data, bytes) else data.encode())
        fixture.chmod(mode)
        check(*options, path=fixture, **kw)

    check(path="")
    check(path=default, ok=False)
    if ssh.exists():
        raise AssertionError("config discovery created .ssh")
    ssh.mkdir(mode=0o700)
    check(path="")
    default.write_text("Port 2222\nUser file\n", encoding="ascii")
    default.chmod(0o600)
    check(path="", user="file", port=2222)
    check(path="~/.ssh/config", user="file", port=2222)
    check(path="~//.ssh/./config", user="file", port=2222)
    check("Port=33", "Port=44", path="", user="file", port=33)
    linked = tmp / "linked"
    linked.symlink_to(home, target_is_directory=True)
    check(path=linked / ".ssh" / "config", ok=False)
    ssh.chmod(0o770)
    check(path="", ok=False)
    check(path=default, ok=False)
    ssh.chmod(0o700)
    check()
    file("User explicit\n", user="explicit")
    check(path="config", user="explicit")
    default.chmod(0o666)
    check(path="", ok=False)
    check()
    default.unlink()

    for mode in (0o400, 0o440, 0o600, 0o644):
        file(b"", mode=mode)
    for mode in (0, 0o200, 0o602, 0o620, 0o664, 0o666, 0o2600, 0o4600):
        file("Port 2", mode=mode, ok=False)
    file("Port 2", port=2)
    default.symlink_to(fixture)
    check(path="", ok=False)
    check(path=default, ok=False)
    default.unlink()
    os.link(fixture, default)
    check(path=fixture, ok=False)
    default.unlink()
    check(path=ssh, ok=False)
    os.mkfifo(default)
    check(path="", ok=False)
    default.unlink()

    # Metadata discovery must not read or parse a private key. The key
    # loader still validates its own descriptor and all bytes before use.
    key = ssh / "id_ed25519"
    key.write_bytes(b"metadata only")
    for mode in (0o600, 0o400, 0o640, 0o644, 0o700, 0o666):
        key.chmod(mode)
        check(identities=[str(key)] if mode in (0o600, 0o400) else [])
    key.chmod(0o600)
    ssh.chmod(0o707)
    check()
    ssh.chmod(0o700)
    saved = tmp / "original-ssh"
    ssh.rename(saved)
    ssh.symlink_to(saved, target_is_directory=True)
    check(path="", ok=False)
    check()
    ssh.unlink()
    saved.rename(ssh)
    check(identities=[str(key)])
    check("IdentityFile=none")
    check("IdentityFile=~/explicit", identities=[str(home / "explicit")])
    key.write_bytes(b"")
    check()
    key.write_bytes(b"x" * 65536)
    check(identities=[str(key)])
    key.write_bytes(b"x" * 65537)
    check()
    key.write_bytes(b"x")
    os.link(key, tmp / "other-link")
    check()
    key.unlink()
    key.symlink_to(tmp / "other-link")
    check()
    key.unlink()
    os.mkfifo(key)
    check()
    key.unlink()

    file("  # comment\r\nHoSt prod* !Prod-B\r\n"
         "  HostName = %h.example\n User admin\n Port 2022\n"
         "  IdentityFile \"~/.ssh/%n %r #%p\" # tail\n"
         "  IdentityFile '~/literal #2'\n  StrictHostKeyChecking yes\n"
         "Host *.example\n UserKnownHostsFile wrong\n"
         "Host *\n User default\n Port 22\n  IdentityFile ~/fallback",
         "Port=22", "User=early", "IdentityFile=~/first", alias="Prod-A",
         host="prod-a.example", user="early", ask=0,
         identities=[str(home / "first"), str(ssh / "Prod-A early #22"),
                     str(home / "literal #2"), str(home / "fallback")])
    check(path=fixture, alias="prod-b", user="default", identities=[str(home / "fallback")])
    check("HostName=%h.example", "User=Remote", "Port=3030", "ProxyJump=login@jump:22",
          "UserKnownHostsFile=%d/%h-%p", "IdentityFile=~/%n-%r-%u-%p-%j-%%",
          alias="MiXeD", host="mixed.example", user="Remote", port=3030,
          jump="login@jump:22", known=str(home / "mixed.example-3030"),
          identities=[str(home / "MiXeD-Remote-local-3030-jump-%")])
    check("IdentityFile=~/a", "IdentityFile=%d/a", "IdentityFile=~/a",
          "IdentityFile=~/b", identities=[str(home / "a"), str(home / "b")])
    check("ControlPath=none", "ProxyJump=none", "ProxyJump=unused", "ControlPath=/unused")
    check("ControlPath=~/a\\ b=1#c", control=str(home / "a b=1#c"))
    check("BatchMode=yes", "StrictHostKeyChecking=ASK", ask=0, batch=1)
    check("StrictHostKeyChecking=YES", "StrictHostKeyChecking=ask", ask=0)
    check("StrictHostKeyChecking=ask", "StrictHostKeyChecking=yes", ask=1)
    check("BatchMode=no", "BatchMode=yes", "ServerAliveInterval=0", "ServerAliveInterval=2")
    check("ConnectTimeout=1w2D3h4m5s", "ServerAliveInterval=2147483",
          "ServerAliveCountMax=1000", timeout=788645000, interval=2147483000, count=1000)
    check("ConnectTimeout=2147483", "ServerAliveCountMax=1", timeout=2147483000, count=1)
    check("Port=65535", "ProxyJump=foo@[2001:DB8::1]:65535", alias="[::1]",
          host="::1", port=65535, jump="foo@[2001:DB8::1]:65535")
    check("Port=1", "ProxyJump=jump", port=1, jump="jump")
    check("ProxyJump=somewhere:42", jump="somewhere:42")
    local = os.uname().nodename
    digest = hashlib.sha1(f"{local}host22local::1".encode()).hexdigest()
    check("ProxyJump=foo@[::1]:222", "ControlPath=%C-%l-%L-%i-%j", jump="foo@[::1]:222",
          control=f"{digest}-{local}-{local.split('.')[0]}-{os.geteuid()}-::1")
    # The longest strings span many SHA-1 blocks in the socket convention.
    h, u, j = "h" * 254, "u" * 255, "J" * 254
    digest = hashlib.sha1(f"{local}{h}65535{u}{j}".encode()).hexdigest()
    check(f"ProxyJump={j}", f"User={u}", "Port=65535", "ControlPath=%C-%C",
          alias=h, user=u, port=65535, jump=j, control=digest + "-" + digest)

    # Compare only a fixed set of fields shared by both clients. ssh -G
    # leaves IdentityFile templates unexpanded, so use literal paths here.
    text = ("Host d?v-? !dev-z\n HostName %h.internal\n Port 2222\n"
            " User Remote\n BatchMode no\n IdentityFile /tmp/primary\n"
            " ProxyJump admin@jump:3022\n StrictHostKeyChecking yes\n"
            "Host *\n Port 2223\n User Fallback\n IdentityFile /tmp/fallback\n"
            " ConnectTimeout 1m5s\n ServerAliveInterval 30\n ServerAliveCountMax 4\n"
            " UserKnownHostsFile /tmp/known\n ControlPath /tmp/%C-%h-%n-%r-%p\n")
    fixture.write_text(text, encoding="ascii")
    for alias in ("dev-z", "dev-x", "OTHER"):
        for options in ((), ("User=cli", "Port=2200", "IdentityFile=/tmp/cli", "BatchMode=yes")):
            check(*options, path=fixture, alias=alias, **openssh(fixture, alias, options))

    # All untrusted or intentionally invalid fixtures stay inside the
    # disposable native reader. No external SSH command sees these cases.
    bad = ("StrictHostKeyChecking=no", "StrictHostKeyChecking=accept-new",
           "StrictHostKeyChecking=off", "StrictHostKeyChecking=asked", "BatchMode=true",
           "UserKnownHostsFile=none", "UserKnownHostsFile=a b", "ProxyJump=a,b",
           "ProxyJump=ssh://server", "ProxyJump=a@b@c", "ProxyJump=host:0",
           "ProxyJump=[::1", "ProxyJump=[::1]:65536", "ProxyJump=-option",
           "HostName=a/b", "HostName=%p", "HostName=.", "User=../unsafe",
           "IdentityFile=~other/key", "IdentityFile=%", "ControlPath=%Z",
           "IdentityFile=${HOME}/key", "IdentityFile=$(touch bad)", "IdentityFile=`id`",
           "Port=-1", "Port=0", "Port=65536", "Port=18446744073709551638", "Port=1/2",
           "ConnectTimeout=0", "ConnectTimeout=2147484", "ConnectTimeout=4w",
           "ServerAliveInterval=1x", "ServerAliveInterval=2147483s1s",
           "ServerAliveCountMax=1001", "ServerAliveCountMax=0", "ServerAliveCountMax=-1",
           f"LocalCommand=touch {marker}", f"ProxyCommand=touch {marker}", f"Match exec touch {marker}",
           "Include=*", "IgnoreUnknown=*", "ForwardAgent=yes", "PermitLocalCommand=yes",
           "KnownHostsCommand=/bin/true", "RemoteCommand=whoami", "HostKeyAlias=other",
           "CanonicalizeHostname=yes", "User=u extra", "User=\"unterminated", "User=\\",
           "User=", "Port=3#not-a-comment", "Host", "Host !", "#")
    for option in bad:
        check(option, ok=False)
        if option != "#":
            file("Host *\nPort 55\n" + option, ok=False)
    for option in ("Host *", "", "\t", "User=u\nPort 3", "Port=3\r\n", "Port=3\n"):
        check(option, ok=False)
    for alias in ("", "user@host", "a/b", "a:port", ".", "..", "-o", "host\n", "a" * 255):
        check(alias=alias, ok=False)
    for suffix in (b"#\0", b"#\r", b"#\x7f", b"#\x1b", b"#" * 16385,
                   b"Host *\nProxyCommand true", b"Host not-this-one\nInclude other"):
        file(b"Port 2022\n" + suffix, ok=False)
    check("StrictHostKeyChecking=yes", "StrictHostKeyChecking=no", ok=False)
    check("IdentityFile=" + "a" * 4096, ok=False)
    check("ControlPath=" + "%d" * 2047, ok=False)
    check("User=" + "u" * 255, user="u" * 255)
    check("User=" + "u" * 256, ok=False)
    check("IdentityFile=" + "p" * 4095, identities=["p" * 4095])
    check(alias="a" * 254)
    ids = [f"key-{i}" for i in range(16)]
    check(*(f"IdentityFile={key}" for key in ids), identities=ids)
    check(*(f"IdentityFile={key}" for key in [*ids, "overflow"]), ok=False)
    # A short duplicate should never rescan every previous long string.
    long_ids = [chr(97 + i) * 4095 for i in range(15)]
    file("".join(f"IdentityFile {s}\n" for s in long_ids) + "IdentityFile z\n" * 30000,
         identities=[*long_ids, "z"])
    file("Host " + "*" * 1023 + "\nUser matched", user="matched")
    file("Host " + "*" * 1024 + "\nUser ignored", ok=False)
    file(b"#" * 16384 + b"\r\nPort 1", port=1)
    large = (b"#" * 1023 + b"\n") * 1024
    file(large)
    file(large + b"\n", ok=False)

    rng = random.Random(4254)
    for _ in range(128):
        alias = "".join(rng.choices("abAB", k=rng.randint(1, 16)))
        pats = ["".join(rng.choices("aB*?", k=rng.randint(1, 8))) for _ in range(3)]
        if rng.randrange(2):
            pats[0] = "*"
        negative = rng.randrange(3)
        matches = [fnmatch.fnmatchcase(alias.lower(), p.lower()) for p in pats]
        pats[negative] = "!" + pats[negative]
        active = any(matches) and not matches[negative]
        file(f"Host {' '.join(pats)}\n Port 2022\nHost *\n Port 2222",
             alias=alias, port=2022 if active else 2222)
    return count


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    if not shutil.which("ssh"):
        raise SystemExit("OpenSSH ssh is required for offline -G comparisons")
    with tempfile.TemporaryDirectory(prefix="flex-config-") as directory:
        tmp = Path(directory)
        for pipeline in ("ir", "direct"):
            work = tmp / pipeline
            work.mkdir(mode=0o700)
            peer = work / "config-test"
            subprocess.run([compiler, "--native-pipeline", pipeline, SOURCE, "-o", peer],
                           env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            if shutil.which("readelf"):
                headers = subprocess.check_output(["readelf", "-l", peer])
                if b"INTERP" in headers or b"DYNAMIC" in headers:
                    raise AssertionError("unexpected dynamic dependency")
            subprocess.run([peer], env={"PATH": ""}, timeout=10, check=True)
            count = exercise(peer, work)
            print(f"Passed {count} isolated config checks and native tests ({pipeline})")


if __name__ == "__main__":
    main()
