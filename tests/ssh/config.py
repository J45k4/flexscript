"""Offline SSH configuration comparisons, ownership policy and native bounds."""
import fnmatch
import hashlib
import os
import pwd
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "libs/ssh/tests/config.flex"
FIELDS = ("host", "user", "port", "known", "ask", "batch", "timeout",
          "interval", "count", "jump", "control", "agent", "master", "persist",
          "compression", "ids_only", "tty", "kex", "hostkeys", "explicit_certs")


def openssh(path, alias, options, algorithms=False):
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
    persist = values["controlpersist"]
    if persist in ("yes", "no"):
        persist = -int(persist == "yes")
    else:
        persist = 1000 * int(persist)
    return dict(host=values["hostname"], user=values["user"], port=int(values["port"]),
                known=values["userknownhostsfile"],
                ask=int(values["stricthostkeychecking"] == "ask" and not batch),
                batch=batch, timeout=1000 * int(values["connecttimeout"]),
                interval=1000 * int(values["serveraliveinterval"]),
                count=int(values["serveralivecountmax"]), jump=values.get("proxyjump", ""),
                control=values.get("controlpath", ""), agent=values.get("identityagent", ""),
                master={"no": 0, "false": 0, "yes": 1, "true": 1, "auto": 2}[values["controlmaster"]],
                persist=persist, compression=int(values["compression"] == "yes"),
                ids_only=int(values["identitiesonly"] == "yes"),
                tty={"auto": 0, "no": 1, "false": 1, "yes": 2, "true": 2, "force": 3}[values["requesttty"]],
                kex=values["kexalgorithms"] if algorithms else "",
                hostkeys=values["hostkeyalgorithms"] if algorithms else "",
                certificates=[v for k, v in fields if k == "certificatefile"],
                identities=[v for k, v in fields if k == "identityfile"])


def exercise(peer, tmp, prefix=()):
    # Home bytes must never be treated as tokens or wildcard expressions.
    home = tmp / "local %h [home]*?"
    home.mkdir(mode=0o700)
    ssh = home / ".ssh"
    default = ssh / "config"
    fixture = tmp / "config"
    marker = tmp / "should-not-exist"
    count = 0

    def check(*options, path="none", alias="Host", ok=True, local_user="local", **changes):
        nonlocal count
        # Neither the environment nor any shell executable is needed.
        args = [peer, home, local_user, alias, path, "--isolated-system", *options]
        result = subprocess.run([*prefix, *args], cwd=tmp, env={"PATH": "", "HOME": "/wrong"},
                                stdin=subprocess.DEVNULL, capture_output=True,
                                timeout=20 if prefix else 5)
        expected = dict(host=alias.lower(), user=local_user, port=22, known=str(ssh / "known_hosts"),
                        ask=1, batch=0, timeout=15000, interval=0, count=3,
                        jump="", control="", identities=[], agent="", master=0, persist=0,
                        compression=0, ids_only=0, tty=0, kex="", hostkeys="", certificates=[],
                        explicit_certs=int(bool(changes.get("certificates"))))
        expected.update(changes)
        fields = ([str(expected[k]) for k in FIELDS] + expected["certificates"]
                  + [""] + expected["identities"])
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

    compare_openssh(tmp, fixture, check)
    check_options(ssh, home, local, check, file)
    check_includes(ssh, file)
    check_system(tmp, default, check)
    check_budgets(ssh, file)

    # All untrusted or intentionally invalid fixtures stay inside the
    # disposable native reader. No external SSH command sees these cases.
    bad = ("StrictHostKeyChecking=no", "StrictHostKeyChecking=accept-new",
           "StrictHostKeyChecking=off", "StrictHostKeyChecking=asked", "BatchMode=true",
           "UserKnownHostsFile=none", "UserKnownHostsFile=a b", "ProxyJump=a,,b",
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
           "Include=~other/file", "IgnoreUnknown=*", "ForwardAgent=yes", "PermitLocalCommand=yes",
           "KnownHostsCommand=/bin/true", "RemoteCommand=whoami", "HostKeyAlias=other",
           "CanonicalizeHostname=yes", "User=u extra", "User=\"unterminated", "User=\\",
           "User=", "Port=3#not-a-comment", "Host", "Host !", "#")
    bad += ("ProxyJump=,a", "ProxyJump=a,", "ProxyJump=a,none", "ProxyJump=none,a",
            "ProxyJump=a,u@@b", "ProxyJump=a,-bad@b", "ProxyJump=a,user;cmd@b",
            "ProxyJump=a,[::1]:", "ProxyJump=a,::1", "ProxyJump=a,b:0000001",
            "ProxyJump=a,[::1]bad", "ProxyJump=a,b:65536", "ProxyJump=a,b:0",
            "ProxyCommand=ssh -W %h:%p host;cmd", "ProxyCommand=ssh -W %h:%p u@g:22",
            "ProxyCommand=ssh -W %h:%p g extra", "ProxyCommand=ssh -W %h:%p g,g2",
            "ProxyCommand=ssh -W %h:%p -gate", "ProxyCommand=ssh -W %h:%p none",
            "ProxyCommand=ssh -W %h:22 g", "ProxyCommand=ssh -oFoo=x -W %h:%p g",
            "ProxyCommand=/bin/ssh -W %h:%p g", "ProxyCommand=none;true",
            "IdentityAgent=$SSH_AUTH_SOCK", "IdentityAgent=~other/key",
            "CertificateFile=~other/key", "CertificateFile=%q", "ControlMaster=ask",
            "ControlPersist=-1", "ControlPersist=2147484", "ControlPersist=1ms",
            "Compression=true", "IdentitiesOnly=maybe", "RequestTTY=ask",
            "KexAlgorithms=curve25519-sha256,", "KexAlgorithms=,curve25519-sha256",
            "KexAlgorithms=curve25519-sha256,curve25519-sha256",
            "KexAlgorithms=Curve25519-sha256", "KexAlgorithms=ssh-ed25519",
            "HostKeyAlgorithms=ssh-rsa", "HostKeyAlgorithms=ssh-ed25519,ssh-ed25519",
            "HostKeyAlgorithms=curve25519-sha256", "HostKeyAlgorithms=ssh-ed25519,,rsa-sha2-512",
            "Match !all", "Match all user local", "Match host", "Match host ,h", "Match user u,",
            "Match host h,,z", "Match originalhost !", "Match user u localuser", "Match final",
            "Match !exec true", "Match user nobody exec command", "Match host=a unknown=b",
            "Include $HOME/x", "Include `echo`", "Include bad/[", "Include [z-a]", "Include []",
            "Include absent/*/*/*/*/*/*/*/*/*.conf", "Include dir/", "Include ~",
            "Match !user # missing", "Match host=,x", "Match user foo,!")
    for option in bad:
        check(option, ok=False)
        if option != "#":
            file("Host *\nPort 55\n" + option, ok=False)
    for option in ("Host *", "Include=*", "Match all", "", "\t", "User=u\nPort 3", "Port=3\r\n", "Port=3\n"):
        check(option, ok=False)
    for alias in ("", "user@host", "a/b", "a:port", ".", "..", "-o", "host\n", "a" * 255):
        check(alias=alias, ok=False)
    for suffix in (b"#\0", b"#\r", b"#\x7f", b"#\x1b", b"#" * 16385,
                   b"Host *\nProxyCommand true", b"Host not-this-one\nInclude ~other/file"):
        file(b"Port 2022\n" + suffix, ok=False)
    check("StrictHostKeyChecking=yes", "StrictHostKeyChecking=no", ok=False)
    check("IdentityFile=" + "a" * 4096, ok=False)
    check("ControlPath=" + "%d" * 2047, ok=False)
    check("User=" + "u" * 255, user="u" * 255)
    check("User=" + "u" * 256, ok=False)
    check("IdentityFile=" + "p" * 4095, identities=["p" * 4095])
    check(alias="a" * 254)
    ids = [f"key-{i}" for i in range(16)]
    check(*(f"CertificateFile={key}" for key in ids), certificates=ids)
    check(*(f"CertificateFile={key}" for key in [*ids, "overflow"]), ok=False)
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
    # Match usernames and Include globs use case-sensitive comparison.
    # A fixed random seed exercises repeated stars, classes and exclusions.
    random_dir = ssh / "rand"
    random_dir.mkdir(mode=0o700)
    names = ("abc", "aa", "abB", "A", "B", "b", "bAc", "aabc", "Aa", "Ab", "X", "ac")
    for name in names:
        (random_dir / name).write_text(f"IdentityFile {name}\n")
    for _ in range(96):
        pattern = "".join(rng.choices(("a", "b", "A", "?", "*", "[a-c]", "[!b]"),
                                      k=rng.randint(1, 6)))
        matches = sorted(name for name in names if fnmatch.fnmatchcase(name, pattern))
        file(f"Include rand/{pattern}", identities=matches)
        user = rng.choice(names)
        pats = ["".join(rng.choices("abAB*?", k=rng.randint(1, 4))) for _ in range(2)]
        active = fnmatch.fnmatchcase(user, pats[0]) and not fnmatch.fnmatchcase(user, pats[1])
        file(f"User {user}\nMatch user {pats[0]},!{pats[1]}\nPort 33\nMatch all\nPort 44",
             user=user, port=33 if active else 44)
    return count


def compare_openssh(tmp, fixture, check):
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

    # All Includes passed to OpenSSH are absolute, private, static fixtures.
    # Check glob ordering, rule scoping and the distinction between the
    # original alias, HostName and the current remote user.
    include = tmp / "openssh"
    include.mkdir(mode=0o700)
    (include / "20-default.conf").write_text(
        "IdentityFile /tmp/second\nHost other\nPort 2225\n")
    (include / "10-first.conf").write_text(
        "Host dev-*\n IdentityFile /tmp/first\n HostName %h.example\n User Admin\n"
        "Match host *.example,!dev-z.example originalhost dev-? user Admin localuser *\n"
        " Port 2022\n CertificateFile /tmp/dev-cert\n"
        "Match all\n CertificateFile /tmp/every-cert\n")
    fixture.write_text(
        f'Include "{include}/[12]?-*.conf"\n'
        "IdentityFile /tmp/parent\n"
        "Match originalhost dev-* !user Admin\n Port 2023\n"
        "Match all\n User fallback\n Port 2024\n ConnectTimeout 5\n"
        " UserKnownHostsFile /tmp/known\n ProxyJump a@one:22,b@two:2223\n"
        " ControlMaster auto\n ControlPersist 2m5s\n ControlPath /tmp/%j-%C\n"
        " Compression yes\n IdentityAgent /tmp/agent.sock\n IdentitiesOnly yes\n"
        " RequestTTY force\n KexAlgorithms curve25519-sha256\n"
        " HostKeyAlgorithms ssh-ed25519-cert-v01@openssh.com,ecdsa-sha2-nistp256,rsa-sha2-512\n")
    for alias in ("dev-z", "dev-x", "other"):
        for options in ((), ("User=cli", "Compression=no", "ControlMaster=yes",
                              "ControlPersist=0", "CertificateFile=/tmp/early-cert",
                              "RequestTTY=no", "IdentityAgent=none")):
            check(*options, path=fixture, alias=alias, local_user=pwd.getpwuid(os.getuid()).pw_name,
                  **openssh(fixture, alias, options, algorithms=True))


def check_options(ssh, home, local, check, file):
    # Additional private keys are inspected only for metadata. A missing
    # earlier key must not hide a later safe candidate.
    for name in ("id_rsa", "id_ecdsa", "id_ed25519"):
        (ssh / name).write_bytes(b"metadata only")
        (ssh / name).chmod(0o600)
    keys = [ssh / name for name in ("id_ed25519", "id_ecdsa", "id_rsa")]
    check(identities=list(map(str, keys)))
    keys[0].chmod(0o644)
    check(identities=list(map(str, keys[1:])))
    keys[1].chmod(0o644)
    check(identities=[str(keys[2])])
    check("IdentityFile=none")
    check("IdentityFile=only", identities=["only"])
    for key in keys:
        key.unlink()

    check("IdentityAgent=none", "IdentityAgent=/ignored", agent="none")
    check("IdentityAgent=SSH_AUTH_SOCK", agent="SSH_AUTH_SOCK")
    check("IdentityAgent=~/s-%h-%u-%r", "User=B", agent=str(home / "s-host-local-B"), user="B")
    check("CertificateFile=none", explicit_certs=1)
    check("CertificateFile=~/a", "CertificateFile=none", "CertificateFile=%d/a",
          "CertificateFile=~/%h-%p", "CertificateFile=~/%h-%p",
          certificates=[str(home / "a"), str(home / "host-22")])
    check("ControlPersist=0s", "ControlPersist=no", persist=-1)
    check("ControlPersist=yes", "ControlPersist=4s", persist=-1)
    check("ControlPersist=no", "ControlPersist=yes", "ControlMaster=no", "ControlMaster=yes")
    check("ControlPersist=2147483", "ControlMaster=Auto", persist=2147483000, master=2)
    check("Compression=no", "Compression=yes", "IdentitiesOnly=no", "IdentitiesOnly=yes")
    for code, request in enumerate(("auto", "no", "yes", "force")):
        check(f"RequestTTY={request}", tty=code)
    check("ForwardAgent=no", "ForwardX11=no", "CheckHostIP=no", "CanonicalizeHostname=no",
          "PermitLocalCommand=no", "AddKeysToAgent=no", "AddressFamily=any", "UpdateHostKeys=no",
          "HostbasedAuthentication=no", "ProxyUseFdpass=no", "VerifyHostKeyDNS=no")
    check("ProxyCommand=none", "ProxyJump=ignored")
    check("ProxyJump=none", "ProxyCommand=ssh -W %h:%p ignored")
    check("ProxyCommand=ssh -W %h:%p u@gateway", "ProxyJump=ignored", jump="u@gateway")
    file("ProxyCommand ssh\t-W [%h]:%p [::1] # tail", jump="[::1]")
    hops = "one,u@two:22,[2001:db8::1]:2200,three,four,five,six,a@last:22"
    digest = hashlib.sha1(f"{local}host22locallast".encode()).hexdigest()
    check(f"ProxyJump={hops}", "ControlPath=%j-%C", jump=hops, control=f"last-{digest}")
    check(f"ProxyJump={hops},ninth", ok=False)
    check("ProxyJump=ok", "ProxyJump=ignored,", ok=False)
    longest_hop = "u" * 255 + "@" + "j" * 254 + ":65535"
    long_jumps = ",".join([longest_hop] * 7 + ["z" * 218 + "@" + "k" * 254 + ":22"])
    assert len(long_jumps) == 4095
    check("ProxyJump=" + long_jumps, jump=long_jumps)
    kex = "mlkem768x25519-sha256,curve25519-sha256"
    plain = ("ssh-ed25519", "ecdsa-sha2-nistp256", "rsa-sha2-512", "rsa-sha2-256")
    hostkeys = ",".join([*(alg + "-cert-v01@openssh.com" for alg in plain), *plain])
    check(f"KexAlgorithms={kex}", "KexAlgorithms=curve25519-sha256",
          f"HostKeyAlgorithms={hostkeys}", kex=kex, hostkeys=hostkeys)
    check("HostKeyAlgorithms=ssh-ed25519", "HostKeyAlgorithms=ssh-rsa", ok=False)
    file("Host other\nKexAlgorithms=bogus", ok=False)
    file("Match host not-this-user exec true\nPort 2", ok=False)
    file("Match user local originalhost HOST !localuser remote\nPort 3333\n"
         "Match all\nUser Admin\nMatch user admin\nPort 22\nCompression yes\n"
         "Match host=host user=Admin\nRequestTTY yes", user="Admin", port=3333, tty=2)
    file("Match localuser local,!local\nPort 1\nMatch host !other\nPort 2\n"
         "Match host *,!other localuser l?c*\nPort 3", port=3)
    file("Match originalhost dev\nHostName service\nMatch host SERVICE\nPort 4\n"
         "Match originalhost service\nUser wrong", alias="Dev", host="service", port=4)


def check_includes(ssh, file):
    # Relative names use ~/.ssh, including under -F and nested includes.
    # Leaf wildcards exclude dotfiles, sort by byte order, and keep the
    # caller's block active after an included file ends with Host other.
    conf = ssh / "conf.d"
    conf.mkdir(mode=0o700)
    (ssh / "common file").write_text("IdentityFile common\n")
    (conf / "20-z.conf").write_text("Port 2222\nIdentityFile z\nHost other\nIdentityFile missing\n")
    (conf / "10-A.conf").write_text('Include "common file"\nIdentityFile A\nPort 2200\n')
    (conf / ".hidden.conf").write_text("IdentityFile hidden\n")
    (conf / "20-a.Conf").write_text("IdentityFile mixed-case\n")
    file('Include conf.d/*.conf "common file" missing no-dir/*.conf # tail\nIdentityFile last',
         port=2200, identities=["common", "A", "z", "last"])
    file('Include ~/.ssh/conf.d/[!1]?-?.conf ~/.ssh/conf.d/.*.conf',
         port=2222, identities=["z", "hidden"])
    file('Host absent\nInclude conf.d/*\nHost *\nPort 23', port=23)
    file('Include "conf.d/20-z.conf" "conf.d/10-A.conf"\nIdentityFile parent',
         port=2222, identities=["z", "common", "A", "parent"])
    file('Include conf.d/10-A.conf conf.d/10-A.conf', port=2200, identities=["common", "A"])
    for d, key_name in (("x", "x"), ("x-", "minus"), ("x*", "star")):
        folder = ssh / d
        folder.mkdir(mode=0o700)
        (folder / "test.conf").write_text(f"IdentityFile {key_name}\n")
    (ssh / "x-file").write_text("User skipped")
    file("Include x*/*.conf", identities=["star", "minus", "x"])
    file("Include x*/test.conf", identities=["star", "minus", "x"])
    file("Include x*/not-present")
    (conf / "10-A.conf").write_text("Include x*/*.conf\nIdentityFile A\n")
    file("Include conf.d/*.conf", port=2222, identities=["star", "minus", "x", "A", "z"])
    unsafe = conf / "00-unsafe.conf"
    unsafe.symlink_to(ssh / "common file")
    file("Include conf.d/*.conf", ok=False)
    file("Include conf.d/00-unsafe.conf", ok=False)
    unsafe.unlink()
    unsafe.write_text("Port 23")
    unsafe.chmod(0o666)
    file("Include conf.d/*.conf", ok=False)
    unsafe.unlink()
    os.mkfifo(unsafe)
    file("Include conf.d/*.conf", ok=False)
    unsafe.unlink()
    conf.chmod(0o777)
    file("Include conf.d/*.conf", ok=False)
    conf.chmod(0o700)
    (ssh / "x-symlink").symlink_to(conf, target_is_directory=True)
    file("Include x*/*.conf", ok=False)
    file("Include x-symlink/*.conf", ok=False)
    (ssh / "x-symlink").unlink()


def check_system(tmp, default, check):
    # Each child file reopens the same system root, preserving precedence.
    # The driver supplies an isolated private root and owner in place of
    # /etc/ssh, so neither the host's config nor a privileged user is needed.
    system = tmp / "system"
    drops = system / "ssh_config.d"
    drops.mkdir(parents=True, mode=0o700)
    syspath = system / "ssh_config"
    syspath.write_text("Include ssh_config.d/*.conf\nUser system\nPort 999\nIdentityFile system\n")
    (drops / "10-site.conf").write_text("Host *\nServerAliveInterval 15\nPort 777\n")
    (system / "proxy").write_text("Host special machine/*\nProxyCommand unsupported %h\n"
                                  "ProxyUseFdpass yes\nStrictHostKeyChecking no\n")
    (drops / "20-proxy.conf").symlink_to("../proxy")
    check(path="", user="system", port=777, interval=15000, identities=["system"])
    check(path="", alias="special", ok=False)
    default.write_text("User file\nIdentityFile first\nHost ignore\nPort 33\n")
    check(path="", user="file", port=777, interval=15000, identities=["first", "system"])
    check("Port=123", path="", user="file", port=123, interval=15000, identities=["first", "system"])
    check(path=default, user="file", identities=["first"])
    check()
    syspath.write_text("ProxyCommand unsupported\n")
    check(path="", ok=False)
    check(path=default, user="file", identities=["first"])
    # A peer fixture using -F must be independent of distro-wide defaults.
    syspath.write_text("Host *\n SendEnv LANG LC_*\n HashKnownHosts yes\n GSSAPIAuthentication yes\n")
    check(path="", ok=False)
    check(path=default, user="file", identities=["first"])
    syspath.write_text("Include ~/unsafe\n")
    check(path="", ok=False)
    syspath.write_text("Include ssh_config.d/*.conf\n")
    (system / "proxy").chmod(0o666)
    check(path="", ok=False)
    (system / "proxy").unlink()
    (system / "proxy").symlink_to("ssh_config")
    check(path="", ok=False)
    syspath.unlink()
    default.unlink()


def check_budgets(ssh, file):
    # Recursive, width, byte and pattern budgets count the entire input.
    (ssh / "loop").write_text("Include ./loop\n")
    file("Include loop", ok=False)
    (ssh / "loop").write_text("Include loop2\n")
    (ssh / "loop2").write_text("Include loop\n")
    file("Include loop", ok=False)
    for i in range(1, 17):
        (ssh / f"level{i}").write_text(f"Include level{i + 1}\n" if i < 16 else "Port 23\n")
    file("Include level1", port=23)
    (ssh / "level16").write_text("Include level17\n")
    (ssh / "level17").write_text("Port 24")
    file("Include level1", ok=False)
    (ssh / "empty").write_text("")
    file("Include empty\n" * 255)
    file("Include empty\n" * 256, ok=False)
    file("Include absent\n" * 512)
    file("Include absent\n" * 513, ok=False)
    (ssh / "large").write_bytes((b"#" * 1023 + b"\n") * 1024)
    file("Include large\n" * 3)
    file("Include large\n" * 4, ok=False)
    many = ssh / "many"
    many.mkdir(mode=0o700)
    for i in range(257):
        (many / str(i)).write_text("")
    file("Include many/*", ok=False)


def main():
    if len(sys.argv) > 3 or (len(sys.argv) == 3 and sys.argv[2] != "--arm64"):
        raise SystemExit("usage: python3 tests/ssh/config.py [COMPILER [--arm64]]")
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    env = {**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}
    if not shutil.which("ssh"):
        raise SystemExit("OpenSSH ssh is required for offline -G comparisons")
    with tempfile.TemporaryDirectory(prefix="flex-config-") as directory:
        tmp = Path(directory)
        for pipeline in ("ir", "direct"):
            work = tmp / pipeline
            work.mkdir(mode=0o700)
            peer = work / "config-test"
            command = [compiler, "--native-pipeline", pipeline]
            subprocess.run([*command, SOURCE, "-o", peer], env=env, check=True)
            if shutil.which("readelf"):
                headers = subprocess.check_output(["readelf", "-l", peer])
                if b"INTERP" in headers or b"DYNAMIC" in headers:
                    raise AssertionError("unexpected dynamic dependency")
            subprocess.run([peer], env={"PATH": ""}, timeout=10, check=True)
            count = exercise(peer, work)
            checked = work / "config-checked"
            subprocess.run([*command, "--native-safety", "checked", SOURCE, "-o", checked],
                           env=env, check=True)
            subprocess.run([checked], env={"PATH": ""}, timeout=15, check=True)
            print(f"Passed {count} isolated config checks and raw/checked native tests ({pipeline})")
        if len(sys.argv) == 3:
            requested = os.environ.get("FLEXSCRIPT_QEMU_AARCH64")
            qemu = (shutil.which(requested) if requested else
                    shutil.which("qemu-aarch64") or shutil.which("qemu-aarch64-static"))
            if not qemu:
                raise SystemExit("Set FLEXSCRIPT_QEMU_AARCH64 to the QEMU user-mode executable")
            work = tmp / "arm64"
            work.mkdir(mode=0o700)
            peer = work / "config-arm64"
            builder = work / "builder"
            subprocess.run([compiler, ROOT / "scripts/build-ssh-arm64.flex", "-o", builder],
                           env=env, check=True)
            subprocess.run([builder, compiler, SOURCE, "-o", peer], env=env, check=True)
            subprocess.run([qemu, peer], env={"PATH": ""}, timeout=20, check=True)
            count = exercise(peer, work, prefix=(Path(qemu).resolve(),))
            print(f"Passed {count} isolated config checks and raw native tests (ARM64 under QEMU)")


if __name__ == "__main__":
    main()
