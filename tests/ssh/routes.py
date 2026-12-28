"""Combine independently authenticated hops with a persistent native master."""
from contextlib import ExitStack
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

import algorithms
import identity
from cli import Client, config, DATA, ROOT
from fixture import temporary_peer, trust


def logins(*peers):
    return tuple((f.dir / "sshd.log").read_bytes().count(b"Accepted publickey for ") for f in peers)


def retired(path, timeout=6):
    end = time.monotonic() + timeout
    while path.exists() and time.monotonic() < end:
        time.sleep(.025)
    assert not path.exists(), "master socket remained after shutdown or idle deadline"


def routes(client, first, middle):
    f = client.peer
    peers = (first, middle, f)
    box = "BatchMode yes\n" + config(f, "box")
    gateways = config(middle, "middle") + config(first, "first")
    client.config.write_text(box + gateways)
    p = client.run("-vC", "-J", f"{first.user}@first:{first.port},middle", "box", "cat; exit 41",
                   data=DATA, out=DATA, err=None, code=41)
    assert p.stderr.count(b"Jump host ") == 2 and p.stderr.count(b" ED25519 SHA256:") == 3
    assert logins(*peers) == (1, 1, 1)
    # Every error below must be detected before opening even the first hop.
    for jumps in ("first,first", "first,middle,box", "middle,first,middle", "first,,middle"):
        client.run("-J", jumps, "box", "true", code=2, err=None)
    client.config.write_text(box + "  ProxyJump middle\n" + config(middle, "middle") +
                             "  ProxyJump first\n" + config(first, "first") + "  ProxyJump middle\n")
    client.run("box", "true", code=2, err=None)
    assert logins(*peers) == (1, 1, 1)
    nested = (box + "  ProxyCommand ssh -W %h:%p middle\n" + config(middle, "middle") +
              "  ProxyJump first\n" + config(first, "first"))
    client.config.write_text(nested)
    client.run("box", "printf nested", out=b"nested")
    assert logins(*peers) == (2, 2, 2)
    saved = middle.known.read_bytes()
    try:
        trust(middle.known, middle.address, middle.port, first.host.with_suffix(".pub"))
        p = client.run("box", "printf forbidden", code=255, err=None)
        assert b"host key changed" in p.stderr, p.stderr
        assert logins(*peers) == (3, 2, 2)
    finally:
        middle.known.write_bytes(saved)
    return nested


def shared(client, first, middle, listener, nested):
    peers = (first, middle, client.peer)
    path = client.ssh / "persistent"
    policy = "Host box\n  ControlPath ~/.ssh/persistent\n  ControlMaster auto\n"
    # Place global options before Host. The route and each gateway have
    # their own configuration. Prove reuse by counting all three logins.
    client.config.write_text(nested + policy + "  ControlPersist 30s\n")
    before = logins(*peers)
    client.run("-Ocheck", "box", code=255, err=None)
    path.write_text("occupied")
    client.run("box", "true", code=255, err=None)
    client.run("-MN", "box", code=255, err=None)
    assert path.read_text() == "occupied" and logins(*peers) == before
    path.unlink()
    try:
        client.run("box", "printf started", out=b"started")
        assert path.is_socket()
        client.run("-MN", "box", code=255, err=None)
        client.run("-Ocheck", "box", err=b"Master running\n")
        client.run("-T", "box", data=b"printf shell; exit 17\n", out=b"shell", code=17, err=None)
        client.run("-t", "box", "test -t 1 && printf pty", out=b"pty")
        client.run("-oRequestTTY=force", "box", "test -t 1 && printf forced", out=b"forced")
        client.run("-oRequestTTY=yes", "box", "test ! -t 1 && printf pipe", out=b"pipe")
        # No shell, SFTP or listener operation may open a second connection.
        client.files()
        client.forwards(listener)
        client.run("-lwrong", "box", "true", code=255, err=None)
        client.run("box", "cat; printf side >&2; exit 37", data=DATA, out=DATA, err=b"side", code=37)
        assert logins(*peers) == tuple(n + 1 for n in before)
    finally:
        if path.is_socket():
            client.run("-Ostop", "box")
            retired(path)
    client.run("-Ocheck", "box", code=255, err=None)
    # A detached explicit master acknowledges publication before returning.
    # An idle timer lives on the owner and expires even without new clients.
    client.config.write_text(nested + policy + "  ControlPersist 2s\n")
    try:
        client.run("-MN", "box")
        client.run("-Ocheck", "box", err=b"Master running\n")
        client.run("box", "printf again", out=b"again")
        retired(path, 8)
    finally:
        if path.is_socket():
            client.run("-Oexit", "box")
            retired(path)
    client.config.write_text(nested + policy + "  ControlPersist no\n")
    client.run("box", "printf once", out=b"once")
    retired(path)
    assert logins(*peers) == tuple(n + 3 for n in before)


def certificate_route(exe, prefix):
    # Keep one certificate-authenticated connection across command and
    # file channels. Require distinct key exchange and compression policies
    # at the two endpoints, even after both have changed keys.
    method = algorithms.peer_algorithms()[-1]
    with temporary_peer() as target, temporary_peer() as relay:
        client = Client(exe, target, prefix=prefix)
        target.host = identity.generate(target.dir / "host-ecdsa", "ecdsa", 256)
        target.client = identity.generate(target.dir / "user-rsa", "rsa", 2048)
        host_ca = identity.generate(target.dir / "host-ca", "ed25519")
        user_ca = identity.generate(target.dir / "user-ca", "ecdsa", 256)
        host_cert = identity.certificate(target.host, host_ca, target.address, host=True)
        user_cert = identity.certificate(target.client, user_ca, target.user)
        authorized = target.client.with_suffix(".pub")
        authorized.write_bytes(b"cert-authority " + user_ca.with_suffix(".pub").read_bytes())
        authority = f"@cert-authority [{target.address}]:{target.port} ".encode()
        target.known.write_bytes(authority + host_ca.with_suffix(".pub").read_bytes())
        host_type = "ecdsa-sha2-nistp256-cert-v01@openssh.com"
        client.config.write_text("BatchMode yes\nStrictHostKeyChecking yes\nInclude sites/*.inc\n")
        sites = client.ssh / "sites"
        sites.mkdir(mode=0o700)
        (sites / "box.inc").write_text(
            config(target, "box") + f"  CertificateFile {user_cert}\n  HostKeyAlgorithms {host_type}\n"
            f"  KexAlgorithms {method}\n  ProxyJump relay\n  ControlPath ~/.ssh/mux\n"
            "  ControlMaster auto\n  ControlPersist 60s\nMatch originalhost box\n  Compression yes\n")
        (sites / "relay.inc").write_text(
            config(relay, "relay") + f"  Compression no\n  KexAlgorithms {algorithms.CLASSIC}\n")
        source, copy = client.home / "source", client.home / "copy"
        destination = target.dir / "remote file"
        source.write_bytes(algorithms.DATA)
        path = client.ssh / "mux"
        options = ("LogLevel DEBUG2", "Compression yes")
        host_options = options + ("HostKeyAlgorithms " + host_type,)
        with target.server(host_certificate=host_cert, limit="64K", options=host_options), \
                relay.server(target.port, limit="64K", options=options):
            try:
                client.run("box", "cat; printf side >&2; exit 42", data=algorithms.DATA,
                           out=algorithms.DATA, err=b"side", code=42)
                client.run("-Ocheck", "box", err=b"Master running\n")
                client.run("--put", "box", source, destination)
                assert destination.read_bytes() == algorithms.DATA
                copy.write_bytes(algorithms.DATA[:10017])
                client.run("--get", "--resume", "box", destination, copy)
                assert copy.read_bytes() == algorithms.DATA
                client.run("box", "printf complete", out=b"complete")
                assert logins(relay, target) == (1, 1)
            finally:
                if path.is_socket():
                    client.run("-Oexit", "box")
                    retired(path)
            algorithms.selections((target.dir / "sshd.log").read_bytes(), method, algorithms.ZLIB)
            algorithms.selections((relay.dir / "sshd.log").read_bytes(), algorithms.CLASSIC, "none")
        return client.count


def maximum_route(exe, prefix):
    # Start from the destination so each listener can permit just its
    # already-bound successor. Resolve a ninth nested hop without dialing.
    with ExitStack() as stack:
        target = stack.enter_context(temporary_peer())
        stack.enter_context(target.server(force="printf routed"))
        peers = [target]
        for _ in range(8):
            hop = stack.enter_context(temporary_peer())
            stack.enter_context(hop.server(peers[0].port))
            peers.insert(0, hop)
        client = Client(exe, target, prefix=prefix)
        names = [f"gate{i}" for i in range(8)]
        rules = ("BatchMode yes\n" + config(target, "box") + "  ProxyJump " + ",".join(names) + "\n"
                 + "".join(config(peer, name) for peer, name in zip(peers, names)))
        client.config.write_text(rules)
        reply = client.run("-vT", "box", "true", out=b"routed", err=None)
        assert reply.stderr.count(b"Jump host ") == 8
        assert logins(*peers) == (1,) * 9
        client.config.write_text(rules + "  ProxyJump extra\nHost extra\n  HostName 127.0.0.1\n  Port 1\n")
        client.run("box", "true", code=2, err=None)
        assert logins(*peers) == (1,) * 9
        return client.count


def exercise(exe, prefix=()):
    boundaries = maximum_route(exe, prefix)
    certificates = certificate_route(exe, prefix)
    with temporary_peer() as f, temporary_peer() as first, temporary_peer() as middle, \
            socket.create_server(("127.0.0.1", 0)) as listener:
        listener.settimeout(10)
        with f.server(listener.getsockname()[1], limit="128K", allow_remote=True), \
                middle.server(f.port, limit="128K"), first.server(middle.port, limit="128K"):
            client = Client(exe, f, prefix=prefix)
            nested = routes(client, first, middle)
            shared(client, first, middle, listener, nested)
            return boundaries + certificates + client.count


def main(compiler):
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    with tempfile.TemporaryDirectory() as work:
        for pipeline in ("ir", "direct"):
            exe = Path(work) / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/examples/client.flex",
                            "-o", exe], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            print(f"Passed {exercise(exe)} multi-hop and shared CLI checks ({pipeline})", flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
