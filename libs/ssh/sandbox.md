# Sandboxed SSH commands and shells

The [launcher](examples/launcher.flex) owns the local files, TCP connection
setup, signing key and terminal. A separate [checked worker](examples/worker.flex)
speaks SSH with the server. Both are static native Flexscript executables.
Neither invokes a local shell, OpenSSH, an agent or a dynamic library.
The SSH implementation is experimental and needs independent security review.

## Build and run

Build both images together in a trusted directory. On Linux x86-64, run
these commands from the repository root with a compiler supporting
[checked native code](../../docs/native-safety.md).

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
mkdir -p build/ssh
"$compiler" libs/ssh/examples/launcher.flex -o build/ssh/flexssh-sandbox
"$compiler" --native-safety checked \
    --native-allow socket:3 --native-allow socket:4 \
    --native-allow clock --native-allow random \
    libs/ssh/examples/worker.flex -o build/ssh/flexssh-worker
```

For Linux ARM64 use the [SSH cross-builder](arm64.md#checked-transport)
for **both** images. The worker needs a kernel that supports seccomp
filters. QEMU user mode cannot install them. The launcher needs procfs
and Linux support for `openat2`, `statx`, `close_range` and `execveat`.
Use an ordinary user account with stdin, stdout and stderr open.

```text
flexssh-sandbox HOST PORT KNOWN_HOSTS USER key|protected FILE exec COMMAND
flexssh-sandbox HOST PORT KNOWN_HOSTS USER key|protected FILE shell [TERM]
```

Provision the Ed25519 host key through a trusted channel in
[known_hosts](hosts.md), and authorize the corresponding user public key
on the server. There is no automatic trust on first use. Supply the entire
remote command as one argument. The remote server chooses how to interpret
it. Keep secrets and untrusted interpolation out of command arguments.
Hostnames, usernames and terminal names are limited to 255 bytes each,
and the command is limited to 32768 bytes. Each must be nonempty.

```sh
build/ssh/flexssh-sandbox example.org 22 "$HOME/.ssh/known_hosts" \
    alice key "$HOME/.ssh/id_ed25519" exec 'uname -a'
build/ssh/flexssh-sandbox example.org 22 "$HOME/.ssh/known_hosts" \
    alice key "$HOME/.ssh/id_ed25519" shell xterm-256color
```

Use `protected FILE` with a private pipe already open for reading on
descriptor 3. Supply 1–1024 bytes ending at LF or EOF. The launcher rejects
a tty on that descriptor and bounds the read to 15 seconds. The session
retains stdin. Passphrases, key bytes and file names are never sent to the
worker. The launcher does not use SSH configuration, discover identities or
support forwarding, SFTP or additional authentication factors in this mode.

An `exec` session relays binary stdin, stdout and stderr separately. A
`shell` requests a remote PTY, defaults to `xterm-256color` and relays
window changes. The remote PTY can merge stdout and stderr. The launcher
returns the remote status in 0–255, 2 for usage or 255 with a local
diagnostic for failure. Missing status and a worker crash both fail. A
remote status of 127 or 255 alone is a normal result.

## Trust and isolation

1. The [launch code](sandbox-launch.flex) disables core dumps, requires
   matching real and effective IDs, sets no-new-privileges and rejects
   `READ_IMPLIES_EXEC`. It discards unrelated inherited descriptors. It
   locates `flexssh-worker` beside `/proc/self/exe`, opens that exact image
   and uses `execveat` on its descriptor with an empty environment and
   just a fixed program name. Changing `PATH`, the current directory or
   `argv[0]` cannot select another executable.
2. The worker inherits **only two connected sockets**. Descriptor 3 is
   the TCP connection. Descriptor 4 is one end of an anonymous Unix
   `SOCK_SEQPACKET` pair. There is no worker stdio grant. Its
   [seccomp policy](../../docs/native-seccomp.md) allows connected-socket
   operations on 3 and 4, clock access, randomness and the checked runtime
   operations. It cannot open a path, create another socket, connect,
   duplicate descriptors, issue terminal ioctls or execute a command locally.
   Startup probes reject a raw build and common extra grants. No fallback
   launches an unrestricted client. Worker limits are 512 MiB of address
   space and 600 seconds of CPU time, or stricter inherited limits. Linux
   kills the worker if its parent dies.
3. The [worker](sandbox-worker.flex) verifies the signed initial key
   exchange. It sends a 32-byte server public key, the 32-byte session
   ID and the 64-byte initial host signature to the
   [broker](sandbox-broker.flex). The broker checks the exact host and
   port against its local trust snapshot, including revocations, and
   independently verifies the signature over that ID. It returns the
   approved pin. The worker checks it with `ssh_verify_key` before
   requesting authentication.
4. Only then does the broker open the [private key](keys.md) and read any
   passphrase. It constructs and signs **one** RFC 4252 public-key request
   with that session ID, the local username and the public key derived
   from the local seed. There is no arbitrary signing operation. The broker
   wipes and releases its key buffers before replying. The worker rebuilds
   the request with the SSH codec, verifies the returned signature and
   authenticates with the server. The broker waits for success before
   sending the command or terminal request.
5. After the channel opens, the broker alone changes tty mode. It uses
   the [terminal helpers](terminal.md) to watch signals, restore the local
   tty on handled exits and forward resizes. The [local protocol](sandbox.flex)
   accepts a one-byte tag and at most 32 KiB of payload per record.
   Truncated, oversized, malformed and out-of-phase records fail. The
   broker uses one input slot and two output slots. Only stdout and
   stderr are output destinations. The checked worker polls a single
   socket at a time, checking the local queue between TCP waits of at most
   15 ms. A partial SSH packet or rekey can block until its SSH deadline.
   Setup and worker output records allow 30 seconds per exchange. An idle
   interactive session has no overall wall-clock deadline.

The key, trust file and executable must be readable, singly linked regular files.
Symlinks in any path component are rejected. The key must belong to the
effective user with mode 0400 or 0600, at most 64 KiB. The trust file
(up to 1 MiB) and worker must belong to that user or root, with no group
or other write permission and no special mode bits. Each snapshot requires
EOF at the declared length and matching inode, length, mtime and ctime
before and after reading.

**Limits of the design.** Trust the installation and enclosing directories,
compiler, launcher, local resolver configuration, kernel and checked
runtime. The probes do not attest the installed code or enumerate every
possible grant. A compromised worker still has the connected peer, the
session contents, and access to the brokered streams during a session.
The broker verifies the host's signature over the supplied session ID.
It cannot establish independently that the ID belongs to this particular
socket or that the remote program actually ran. Remote terminal bytes can
contain escape sequences. SIGKILL and machine failure can prevent terminal
restoration. Memory wiping cannot guarantee physical erasure.

## Reproduce the checks

```sh
for pipeline in ir direct; do
    "$compiler" --native-pipeline "$pipeline" libs/ssh/tests/sandbox.flex \
        -o "build/ssh/test-sandbox-$pipeline"
    PATH='' "build/ssh/test-sandbox-$pipeline"
done
"$compiler" verify libs/ssh/proofs/sandbox.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
python3 -B tests/ssh/sandbox.py "$compiler"
```

The [native tests](tests/sandbox.flex) compare the two authentication
encoders for every allowed username length, change the host proof and send
malformed records through a private socket pair. The
[source contracts](proofs/sandbox.flex) cover argument and record lengths, output and
EOF decisions, file and descriptor checks, the session-ID release gate,
the signing header and suffix, resource caps and rejection before trust.
They leave the underlying crypto, system calls, process isolation and
end-to-end progress of the loops outside their scope.

The [optional interoperability tests](../../tests/ssh/sandbox.py) require
Python 3, procfs, `ssh-keygen` and an unprivileged loopback-only `sshd`.
They use disposable keys and an empty native `PATH`. They inspect the
running worker, exercise both pipelines, reject unsafe files and incorrect
worker builds, check failed trust without reading the passphrase pipe, and
exercise command streams, rekeying, PTY geometry and tty restoration on
normal exit, interruption and worker death. With IPv6 loopback available
they also check hashed and revoked entries for both spellings of `::1`.
They do not use the user's SSH configuration or system service.
