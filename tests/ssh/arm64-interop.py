"""Use the existing disposable OpenSSH fixtures with AArch64 raw ELFs."""
import os
from pathlib import Path
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile

import algorithms
import cli
import interop
import net
import routes


def main():
    if len(sys.argv) != 2 or not __debug__:
        raise SystemExit("Usage: python3 tests/ssh/arm64-interop.py /path/to/compiler (assertions enabled)")
    requested = os.environ.get("FLEXSCRIPT_QEMU_AARCH64")
    qemu = shutil.which(requested) if requested else shutil.which("qemu-aarch64") or shutil.which("qemu-aarch64-static")
    if not qemu:
        raise SystemExit("Set FLEXSCRIPT_QEMU_AARCH64 to the QEMU user-mode executable")
    compiler = Path(sys.argv[1]).resolve()
    env = {**os.environ, "FLEXSCRIPT_LIB": str(interop.ROOT / "libs")}
    with tempfile.TemporaryDirectory(prefix="flexssh-arm64-") as directory:
        work = Path(directory)
        builder = work / "builder"
        subprocess.run([compiler, interop.ROOT / "scripts/build-ssh-arm64.flex", "-o", builder], check=True, env=env)

        def cross(source):
            source = interop.ROOT / source
            image = work / (source.parent.name + "-" + source.stem)
            subprocess.run([builder, compiler, source, "-o", image], check=True, env=env)
            # The shared tests expect one executable per program and clear
            # PATH. exec preserves the pid for the PTY signal checks.
            wrapper = image.with_suffix(".sh")
            command = shlex.join([str(Path(qemu).resolve()), str(image)])
            wrapper.write_text(f'#!/bin/sh\nexec {command} "$@"\n')
            wrapper.chmod(0o700)
            return wrapper

        client = cross("libs/ssh/examples/client.flex")
        server = cross("libs/ssh/examples/echo-server.flex")
        reuse = cross("tests/ssh/reuse.flex")
        probe = cross("libs/ssh/tests/net.flex")
        # Several standalone tests use a 4 KiB guard-page or pipe split.
        # File, DNS and live SSH fixtures have no such host assumption.
        if os.sysconf("SC_PAGE_SIZE") == 4096:
            tests = sorted((interop.ROOT / "libs/ssh/tests").glob("*.flex"))
            for source in tests:
                program = probe if source.name == "net.flex" else cross(source)
                subprocess.run([program], stdin=subprocess.DEVNULL, env=interop.NATIVE, check=True, timeout=120)
            print(f"ARM64 standalone SSH tests passed ({len(tests)} programs)", flush=True)
        else:
            print("Skipping 4 KiB standalone SSH tests on this host", flush=True)
        net.check_addresses(probe, work)
        net.fixtures(probe, work)
        print("ARM64 TCP and DNS fixtures passed", flush=True)
        available = algorithms.peer_algorithms()
        algorithms.client_test(client, available)
        algorithms.server_test(server, client, available)
        print("ARM64 key exchange, compression and rekey passed in both roles", flush=True)
        with interop.temporary_peer() as fixture, interop.temporary_peer() as hop, \
                socket.create_server(("127.0.0.1", 0)) as listener:
            listener.settimeout(10)
            # Execute the ELF directly via QEMU. A script interpreter can
            # reuse a deliberately closed standard descriptor for the script.
            runner = cli.Client(client.with_suffix(""), fixture, prefix=(Path(qemu).resolve(),))
            runner.exercise(listener, hop, arm=True)
            print(f"ARM64 client options and jump host passed ({runner.count} checks)", flush=True)
        count = routes.exercise(client.with_suffix(""), prefix=(Path(qemu).resolve(),))
        print(f"ARM64 multi-hop and shared CLI passed ({count} checks)", flush=True)
        with interop.temporary_peer() as fixture:
            interop.native_client(client, reuse, fixture)
            print("ARM64 client and OpenSSH passed", flush=True)
        with interop.temporary_peer() as fixture:
            interop.terminal(client, fixture)
            print("ARM64 PTY, signals and terminal restoration passed", flush=True)
        with interop.temporary_peer() as fixture:
            interop.native_server(server, fixture)
            interop.native_server(server, fixture, client)
            print("ARM64 server with OpenSSH and ARM64 clients passed", flush=True)
        interop.ipv6_client(client)


if __name__ == "__main__":
    main()
