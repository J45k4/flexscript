# Linux ARM64 SSH

Build on a Linux x86-64 host with a current Flexscript compiler. The
[cross-builder](../../scripts/build-ssh-arm64.flex) produces a static,
little-endian AArch64 Linux PIE. It needs no ARM sysroot, cross C compiler,
linker, target libc or external SSH client. The SSH implementation remains
experimental and needs independent security review.

From the repository root, build the client and the loopback echo service.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=build/stage2
mkdir -p build/ssh-arm64
builder=build/ssh-arm64/cross
"$compiler" scripts/build-ssh-arm64.flex -o "$builder"
"$builder" "$compiler" libs/ssh/examples/client.flex -o build/ssh-arm64/client
"$builder" "$compiler" libs/ssh/examples/echo-server.flex -o build/ssh-arm64/echo-server
```

The installed library bundle also includes the builder and adapter
contracts. From a writable directory, set `prefix` to the installation
prefix and run

```sh
compiler="$prefix/bin/flexscript"
share="$prefix/share/flexscript"
export FLEXSCRIPT_LIB="$share/libs"
"$compiler" "$share/scripts/build-ssh-arm64.flex" -o ./build-ssh-arm64
./build-ssh-arm64 "$compiler" "$share/libs/ssh/examples/client.flex" -o ./flexssh-arm64
"$compiler" verify "$share/tests/ssh/arm64-proof.flex" --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

Use the same builder with your own entry point, including programs using
`import "ssh";` or `import "ssh/net.flex";`. The [client arguments and
trust policy](README.md) and [TCP, timeout and DNS APIs](net.md) are shared
with x86-64. Keep using the normal compiler directly for x86-64 builds.

On the ARM64 system, use an independently provisioned trust file and
identity. For example, to run `uname -a` with an explicit destination
and no configuration file, use

```sh
./client -F none -oUserKnownHostsFile="$HOME/.ssh/known_hosts" \
    -i "$HOME/.ssh/id_ed25519" -p 2222 user@host uname -a
```

The [trust file](hosts.md) must match the server's key or host CA under
`[host]:2222`. The [configuration reference](config.md) describes the
independent settings needed for each gateway.

## Checked transport

The [checked ABI](../../docs/arm64.md) accepts preconnected sockets. Creating
listeners, resolving names, opening keys and driving a terminal require the
raw ABI. For a split session, build the raw launcher and its checked sibling
together in a directory controlled by the installing user.

```sh
"$builder" "$compiler" libs/ssh/examples/launcher.flex -o build/ssh-arm64/flexssh-sandbox
"$builder" "$compiler" --native-safety checked \
    --native-allow socket:3 --native-allow socket:4 \
    --native-allow clock --native-allow random \
    libs/ssh/examples/worker.flex -o build/ssh-arm64/flexssh-worker
```

The launcher connects TCP and starts the worker with descriptor 3 for the
network and descriptor 4 for the local broker. Its identity checks and key
operations rely on a trusted installation, private key permissions, procfs,
`openat2`, `statx`, `close_range` and `execveat`. The worker needs kernel
seccomp filtering. QEMU user mode cannot reproduce that policy. Run the
checked pair on Linux ARM64 or in the full-system guest described below.

## How the ABI is selected

`--target linux-arm64` selects machine code and the compiler's native
allocation runtime. It leaves application syscall numbers and structure
layouts verbatim. Using that option alone on the ordinary SSH sources can
issue unrelated syscalls. The builder instead stages a private set of local
modules, compiles it with `--target linux-arm64` and removes the staged
files. The originals stay intact, including their contracts.

* Imports resolve first beside the importing module, then under
  `FLEXSCRIPT_LIB` (default `libs`) with the optional `.flex` suffix.
  Device and inode identify repeated modules. Use ordinary local import
  paths without backslash escapes. URL imports and `extend` are unsupported.
* The builder replaces standalone `syscall` identifiers in the entry point
  and all transitive dependencies. It preserves comments, strings and longer
  identifiers. The [ABI adapter](linux-arm64.flex) alone issues AArch64
  syscalls. The input application must use Linux x86-64 syscall conventions
  throughout. This is a limited profile for SSH, its crypto dependencies and
  related tools. The table `sa64_nr` lists the supported numbers.
* Unsupported decimal or hexadecimal syscall numbers supplied directly
  cause a build error. Computed unknown numbers return `-ENOSYS`. The
  adapter preserves all six arguments for calls with unchanged layouts.
  `fork` uses `clone(SIGCHLD,0,0,0,0)`. This is the only supported
  `clone` form. The jump and launcher code uses the default `SIGCHLD`
  disposition, `close_range` and `wait4`. Keep the existing single-threaded
  signal handling with `signalfd`.
* Millisecond `poll` waits become `ppoll` with a freshly initialized
  16-byte timespec, a null signal mask and an eight-byte kernel mask size.
  The timeout uses a private writable literal, avoiding a fresh checked
  allocation on every idle wait. Raw terminal waits also support −1 for
  an infinite wait. The checked runtime requires a finite timeout.
* `open` and pathname stat operations use their `*at` equivalents.
  `openat`, the 24-byte `openat2` structure, `pipe2` and `fcntl` status
  flags account for the different ARM64 bit positions of `O_DIRECTORY`,
  `O_NOFOLLOW`, `O_DIRECT` and `O_LARGEFILE`. After a successful stat the
  adapter converts the 128-byte kernel layout into the caller's 144-byte
  x86-64 buffer. This preserves ownership, link count, mode, size and
  timestamps for the key, host and transfer checks. `statx` is unchanged.

## Reproduce the tests

Build the [native test runner](../../tests/ssh/arm64.flex) with the host
compiler. Use an ARM64 Linux kernel Image supporting initramfs, PL011,
IPv4, IPv6, Unix sockets, procfs, file locking, `signalfd` and seccomp
filters. The [guest harness](../../scripts/lib/arm64-guest.flex) attaches
no NIC or host drive. Only the guest loopback interface is brought up.

```sh
"$compiler" tests/ssh/arm64.flex -o build/ssh-arm64/test
FLEXSCRIPT_ARM64_KERNEL=/path/to/Image \
FLEXSCRIPT_QEMU_SYSTEM_AARCH64=/path/to/qemu-system-aarch64 \
    build/ssh-arm64/test "$compiler"
```

Without `FLEXSCRIPT_ARM64_KERNEL` the runner still verifies the
[adapter contracts](../../tests/ssh/arm64-proof.flex) with `--no-trusted`,
checks the builder's failure behavior and inspects the ELF headers. It
prints an explicit guest skip. The contracts cover flag conversion in both
directions, stat conversion at any writable 144-byte buffer, finite timeout
encoding, the syscall number table and rejection of out-of-range IDs.
They do not prove the import scanner, kernel, compiler or end-to-end SSH
protocol.

The [guest tests](../../tests/ssh/arm64-network.flex) check key permissions,
symlink rejection, stat fields against `statx`, a Unix control socket,
IPv6, IPv4 timeouts and refusal, hosts-file lookup and a
[private DNS peer](../../tests/ssh/arm64-dns.flex). The peer sends a wrong
ID and then a truncated UDP reply, requiring a TCP retry. The resolved
connection carries [two checked SSH processes](../../tests/native-safety/ssh.flex)
through host verification, login, rekey and command execution. Separate
sessions exercise the raw client's option syntax and the launcher with a
checked worker, checking both output streams and the remote exit code.
The tests also deliver `SIGWINCH`, check the restored signal mask and verify
that a forked jump helper keeps exactly its two designated sockets. The
runner constructs two public test identities inside its private initramfs.

For independent interoperability, an unprivileged user with QEMU user mode,
OpenSSH client and server tools and Python 3 can also run

```sh
python3 -B tests/ssh/arm64-interop.py "$compiler"
```

This [optional driver](../../tests/ssh/arm64-interop.py) reuses the
[TCP and DNS](../../tests/ssh/net.py), [CLI](../../tests/ssh/cli.py) and
[OpenSSH fixtures](../../tests/ssh/interop.py) with disposable keys and
loopback listeners. It runs the raw ARM64 binaries, including [key exchange,
compression and rekey in both roles](../../tests/ssh/algorithms.py), a route
through two gateways, recursive and resumed SFTP, persistent control
sockets, local, remote and SOCKS5
forwarding, agent login, encrypted keys, PTY restoration and IPv6 when
the host has `::1`. A 4 KiB host also runs the standalone SSH tests, some
of which assume a 4 KiB guard page or pipe buffer. Set
`FLEXSCRIPT_QEMU_AARCH64` to select a user emulator.

The full-system tests passed on Debian Linux 6.12.117 with 4 KiB and
16 KiB pages and a locally built Linux 7.4-rc5 with 64 KiB pages. The
guest reads `AT_PAGESZ` at startup. The independent OpenSSH tests used
QEMU user mode on a 4 KiB x86-64 Linux host. Neither run constitutes
physical ARM64 hardware validation.

To reproduce the 64 KiB test kernel, use the
[configuration fragment](../../tests/ssh/arm64-guest.config) with a
Linux 7.4-rc5 source tree and an LLVM kernel build environment. This
small kernel is intended only for the diskless test guest.

```sh
linux=/path/to/linux-7.4-rc5
out="$PWD/build/ssh-arm64/kernel64"
make -C "$linux" O="$out" ARCH=arm64 LLVM=1 \
    KCONFIG_ALLCONFIG="$PWD/tests/ssh/arm64-guest.config" allnoconfig
make -C "$linux" O="$out" ARCH=arm64 LLVM=1 Image
FLEXSCRIPT_ARM64_KERNEL="$out/arch/arm64/boot/Image" \
    build/ssh-arm64/test "$compiler"
```
