# Sandboxed SSH commands, shells and SFTP

The [launcher](examples/launcher.flex) owns the local files, TCP connection
setup, signing key and terminal. A separate [checked worker](examples/worker.flex)
speaks SSH and SFTP with the server. Both are static native Flexscript executables.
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
flexssh-sandbox HOST PORT KNOWN_HOSTS USER key|protected FILE ACTION
flexssh-sandbox -F CONFIG [-o OPTION] [-p PORT] [-l USER] [-i FILE] [USER@]HOST key|protected ACTION

ACTION     exec COMMAND | shell [TERM] | get REMOTE LOCAL | put LOCAL REMOTE
```

Provision the host key or certificate authority through a trusted channel in
[known_hosts](hosts.md). Host signatures can use Ed25519, ECDSA on NIST P-256,
or RSA with SHA-512 or SHA-256, including their OpenSSH host certificates.
Authorize an **Ed25519 user key** on the server. There is no automatic
trust on first use or interactive enrollment. Supply the entire
remote command as one argument. The remote server chooses how to interpret
it. Keep secrets and untrusted interpolation out of command arguments.
Hostnames, usernames and terminal names are limited to 255 bytes each,
and the command is limited to 32768 bytes. Each must be nonempty.

```sh
build/ssh/flexssh-sandbox example.org 22 "$HOME/.ssh/known_hosts" \
    alice key "$HOME/.ssh/id_ed25519" exec 'uname -a'
build/ssh/flexssh-sandbox example.org 22 "$HOME/.ssh/known_hosts" \
    alice key "$HOME/.ssh/id_ed25519" shell xterm-256color
build/ssh/flexssh-sandbox -F "$HOME/.ssh/config" build-host key get reports/run.txt run.txt
build/ssh/flexssh-sandbox -F "$HOME/.ssh/config" build-host key put input.bin data/input.bin
```

Use `protected FILE` with a private pipe already open for reading on
descriptor 3. Supply 1–1024 bytes ending at LF or EOF. The launcher rejects
a tty on that descriptor and bounds the read to 15 seconds. The session
retains stdin. Passphrases, private keys, local paths and the configuration
file stay with the broker. For the configured form use `protected` without
the positional identity filename.

An `exec` session relays binary stdin, stdout and stderr separately. A
`shell` requests a remote PTY, defaults to `xterm-256color` and relays
window changes. The remote PTY can merge stdout and stderr. The launcher
returns the remote status in 0–255, 2 for usage or 255 with a local
diagnostic for failure. Missing status and a worker crash both fail. A
remote status of 127 or 255 alone is a normal result. Successful transfers
return zero.

## Configuration

The positional form reads no client configuration. Start with `-F` to use
the [native resolver](config.md) for aliases, user and port selection,
paths and connection policy. `-F none` takes options without a config file.
Use separate arguments for each switch and value. The broker resolves the
target, checks the trust snapshot for that destination, and sends the worker
only the bare host, port, timeout, keepalive settings, compression flag and
algorithm preferences. The worker applies them before opening a channel.
The broker independently checks any configured host algorithm list.

The resolved identity list must contain exactly one path. For predictable
selection, specify one `IdentityFile` or `-i`. The resolver can also discover
default identity paths through metadata. The broker uses no agent, user
certificate, gateway or connection sharing. It rejects requests for these
features, multiple identities, `protected` with `BatchMode yes`, and explicit
TTY settings that conflict with the selected action. `StrictHostKeyChecking
ask` still requires prior trust. The worker receives neither a controlling
terminal nor a local input prompt.

## Single-file transfers

Both names identify exact files. Use the same [path rules](sftp.md) as
the native transfer API. Paths are limited to 4095 bytes, each component
to 255 bytes. Avoid `..`, empty components, control bytes and backslashes.
The sandbox supports regular files up to 1 GiB. It rejects existing
destinations, symlinks, directories and multiply linked local uploads.
There is no recursive, overwrite or resume mode.

The [worker](sandbox-sftp.flex) receives just the remote path and, for an
upload, the local size. It opens the SFTP subsystem, checks the remote
path and handles the SFTP replies. The [broker](sandbox-local.flex)
opens the selected local parent and file only after login. It accepts
one declared extent, consecutive 32,256-byte blocks with a possible short
final block, and a final commit record. The block size leaves room for
SFTP headers and a 256-byte handle in a 32 KiB channel packet. A zero-byte
file takes no data records.
The receiver derives each offset and length locally. No worker record can
choose a local file, descriptor, offset, permission or second operation.

* **Download.** The worker checks the open remote file, reads the exact
  size, probes for EOF and checks the path size again. The broker writes
  to a private staging file. It requires the complete stream, a success
  record, a normal worker exit and the expected file size before publishing.
  It prefers `O_TMPFILE` with `linkat` and uses an exclusive random sibling
  plus `RENAME_NOREPLACE` on filesystems without anonymous staging. The
  fallback requires a user-owned parent with no group or other writes.
* **Upload.** The broker checks the source descriptor, size, EOF and
  parent/name metadata again before sending the commit. The worker creates
  an exclusive remote stage, checks its size and identity attributes and
  requests SFTP v3 no-overwrite rename. A failed transfer attempts to remove
  that stage when the connection and metadata still permit it.

Both sides request mode 0600 for new files. Trust the remote server and
directory for remote filesystem semantics. SFTP v3 cannot prove inode
identity or guarantee cleanup after a disconnect. An interrupted operation
can leave a stage, and loss of the final acknowledgment can leave a
completed upload with a local failure report. A successful transfer does
not guarantee crash durability or a stable snapshot of concurrent writes.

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
   Startup probes reject a raw build, missing required grants and common
   extra grants. No fallback launches an unrestricted client. Worker limits
   are 512 MiB of address space and 600 seconds of CPU time, or stricter
   inherited limits. Linux kills the worker if its parent dies.
3. The [worker](sandbox-worker.flex) verifies the signed initial key
   exchange. It sends the negotiated host algorithm ID, key blob length,
   32-byte session ID and signature blob (up to 2048 bytes) in one record,
   then the entire public key or certificate (up to 32768 bytes) in a
   second record. The [broker](sandbox-broker.flex) checks both lengths,
   the destination and port against its trust snapshot, and the signature
   over that ID. Certificates require a matching authority, valid time,
   principal and issuer signature. Revocation of the certificate, issuer
   or subject key vetoes trust. The worker requires an exact echo of the
   approved key blob before marking the session trusted.
4. Only then does the broker open the [private key](keys.md) and read any
   passphrase. It constructs and signs **one** RFC 4252 public-key request
   with that session ID, the local username and the public key derived
   from the local seed. There is no arbitrary signing operation. The broker
   wipes and releases its key buffers before replying. The worker rebuilds
   the request with the SSH codec, verifies the returned signature and
   authenticates with the server. The broker waits for success before
   sending the command, terminal request or remote file name.
5. After the channel opens, the broker alone changes tty mode. It uses
   the [terminal helpers](terminal.md) to watch signals, restore the local
   tty on handled exits and forward resizes. The [local protocol](sandbox.flex)
   accepts a one-byte tag and at most 32 KiB of payload per record.
   Truncated, oversized, malformed and out-of-phase records fail. The
   broker uses one input slot and two output slots. Only stdout and
   stderr are output destinations. The checked worker polls a single
   socket at a time, checking the local queue between TCP waits of at most
   15 ms. After a terminal command exits, the broker echoes the status.
   The worker drains any input queued before that echo under one 30-second
   deadline, so an early remote exit cannot reset a pending status record.
   A partial SSH packet or rekey can block until its SSH deadline.
   Setup, file and worker output records allow 30 seconds per exchange.
   A shorter SSH timeout still applies to SSH I/O. An idle interactive
   session has no overall wall-clock deadline.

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
session contents, and access to the chosen streams during a session.
It can supply arbitrary bytes for a requested download or misreport remote
results. The local user chooses the names and must decide how to use the data.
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
encoders for every allowed username length, change the host proof and pin,
and send malformed records through a private socket pair. The
[source contracts](proofs/sandbox.flex) check the record grammar, setup
directions, single-use signing step, session-ID release gate, signing
header and suffix, file extents, block progress, the download publication
gate, descriptor checks, terminal slots and resource caps. A composed
trace follows both endpoints and the SSH client phase from greeting
through successful login. It takes the results of trust, signature
verification, pin comparison and login as inputs. The contracts leave
cryptography, system calls, process isolation and end-to-end loop progress
outside their scope.

The [optional interoperability tests](../../tests/ssh/sandbox.py) require
Python 3, procfs, `ssh-keygen` and an unprivileged loopback-only `sshd`.
They use disposable keys and an empty native `PATH`. They inspect the
running worker, exercise both pipelines, reject unsafe files and incorrect
worker builds, and check failed trust without reading the passphrase pipe.
They cover all eight host algorithms, Ed25519, RSA and ECDSA authorities,
certificate revocation, configured sessions, binary SFTP, rekeying,
competing destinations, PTY geometry and tty restoration on normal exit,
interruption and worker death.
They exercise the named staging fallback separately, including refusal
of a shared writable parent, even on filesystems supporting `O_TMPFILE`.
With IPv6 loopback available they also check hashed and revoked entries
for both spellings of `::1`.
They do not use the user's SSH configuration or system service.
