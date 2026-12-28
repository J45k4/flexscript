# Native SSH-2

**Experimental in 0.1.0.** The client, embedded server and native crypto
library await independent security review. The [checked contracts](proofs/README.md)
cover selected properties. Use an independently reviewed SSH implementation
for security-critical deployments.

Use [flexssh](cli.md) from the terminal or import `"ssh"` for a native
SSH client and a small embedded server. Both use Flexscript, the
[crypto library](../crypto/README.md) and Linux system calls. Build directly
for x86-64 or use the [ARM64 cross-builder](arm64.md). The static binaries
run without libc, OpenSSL, libssh or an SSH executable. Optional agent
login contacts a local agent you select.

**Compatibility.** The default [key exchange](hybrid.md) prefers
`mlkem768x25519-sha256` and also offers `curve25519-sha256`. Each
direction negotiates an [authenticated cipher](ciphers.md) independently.
ChaCha20-Poly1305 requires strict key exchange. AES-256-GCM and AES-128-GCM
are also available. The client leaves [delayed compression](compress.md)
off unless requested.

The client supports Ed25519, ECDSA P-256 and RSA SHA-2, including
[OpenSSH host certificates](hostkey.md), [user certificates](identity.md),
[local agents](agent.md),
[passwords and keyboard-interactive MFA](mfa.md) and [FIDO security
keys](sk.md). Up to 32 channels can share a client connection. The
embedded server authorizes one user and Ed25519 key and accepts one
session channel at a time. Its server host key is Ed25519.
[Native Git](../git/ssh.md) uses the SSH client for SSH remotes. Its
static build supports local repositories and SSH without a dynamic loader.

## Start with flexssh

Build from the repository root with a current compiler or a
[local bootstrap build](../../docs/bootstrapping.md).

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
mkdir -p build/ssh
"$compiler" --native-pipeline direct libs/ssh/examples/client.flex -o build/ssh/flexssh
"$compiler" --native-pipeline direct libs/ssh/examples/echo-server.flex -o build/ssh/echo-server
"$compiler" --native-pipeline direct tools/flexgit-ssh.flex -o build/ssh/flexgit-ssh
build/ssh/flexssh --help
```

```sh
build/ssh/flexssh -G work
build/ssh/flexssh user@host
build/ssh/flexssh -p 2222 -i ~/.ssh/id_ed25519 user@host uname -a
build/ssh/flexssh -J edge,gateway work
build/ssh/flexssh -S none -oKexAlgorithms=mlkem768x25519-sha256 work uname -a
build/ssh/flexssh --get -r --resume work reports ./reports
build/ssh/flexgit-ssh ls-remote git@work:team/project.git
```

`-G` prints resolved [configuration](config.md) without connecting.
Check any first-use [fingerprint](hosts.md) through a trusted channel
before typing `yes`. Use `-oBatchMode=yes` with pre-provisioned host keys
for automation. The [CLI reference](cli.md) covers identities, transfer
options, sharing, tunnels and the original positional syntax. For an
isolated transport process, build the separate [sandboxed launcher and
checked worker](sandbox.md).

## Run a command

Provision the server's key or its host CA through a trusted channel and put
it in the selected [known_hosts file](hosts.md). For a nondefault port,
use `[host]:port`. Authorize the user's public key on the server. This
complete program runs a fixed command with the caller's standard streams.

```flex
import "ssh";

fn main(argc,argv) {
    if argc!=5 {return 2;}
    let host=load64(argv+8);
    let known=load64(argv+16);
    let user=load64(argv+24);
    let identity=load64(argv+32);
    let s=ssh_connect_known(host,22,known,15000);
    if !s {return 255;}
    let status=255;
    if ssh_auth_key(s,user,identity,0,0) {
        let code=ssh_exec(s,"uname -a");
        if code>=0 && code<=255 {status=code;}
    }
    ssh_close(s);
    return status;
}
```

## Connection and authentication

Use one owner for each session. Connection functions return an opaque
pointer or 0. Check each result. Unless documented otherwise, operations
return 1 on success and 0 on failure. Strings are NUL-terminated. Supply
valid, stable memory for each call and disjoint output storage. Checks on
numeric spans cannot establish whether a native pointer is mapped.

| Function | Contract |
| --- | --- |
| `ssh_connect_known(host,port,path,timeout_ms)` | Connect, verify the host signature and check the specified known_hosts file. Close on failure. |
| `ssh_connect_pinned(host,port,pub,timeout_ms)` | Verify against an independently provisioned raw 32-byte Ed25519 public key. |
| `ssh_connect(host,port,timeout_ms)` | Complete the signed exchange. Host trust is still pending. |
| `ssh_client_fd(fd,host,port,timeout_ms)` | Take ownership of a connected stream socket even on failure. Supply the intended peer identity for verification. |
| `ssh_client_fd_options(fd,host,port,timeout_ms,kex_names,host_names,compress)` | Same ownership. Pass ordered comma-separated lists or 0 for defaults and 0 or 1 for compression. |
| `ssh_connect_config(c)`, `ssh_client_fd_config(fd,c)` | Use a [resolved configuration](config.md) for a direct or preconnected stream. Both still require host verification. Use [routes](channels.md#jump-hosts) for a configured jump. |
| `ssh_verify_host(s,path)` or `ssh_verify_key(s,pub)` | Complete the pending trust decision once. A mismatch ends the session. |
| `ssh_host_fingerprint(s,out,capacity)` | Write the signed key's SHA-256 fingerprint and NUL. Supply 51 bytes or more. Returns 50 or −1. |
| `ssh_verify_host_interactive(s,path,ask,timeout_ms)` | Verify locally, optionally asking about an unknown host on the controlling terminal. Persist trust before login. |
| `ssh_cipher_tx(s)`, `ssh_cipher_rx(s)` | Borrow the current directional cipher names after the first exchange. |
| `ssh_kex(s)`, `ssh_host_algorithm(s)` | Read the current key exchange and the initial signed host algorithm on a live session. |
| `ssh_compression(s,sending)` | True while compression is active on send (1) or receive (0). Both stay false through login. |
| `ssh_auth_key(s,user,path,pass,pass_n)` | Load one [Ed25519, P-256 or RSA private key](identity.md). Use `0,0` for a plain key. Encrypted keys use bcrypt and AES-256-CTR. |
| `ssh_auth_seed(s,user,seed)` | Sign with a raw 32-byte Ed25519 seed. Wipe caller-owned secrets when finished. |
| `ssh_auth_agent(s,user,socket,pub)` | Request a [local agent signature](agent.md) with one selected raw public key and verify the returned signature locally. |
| `ssh_auth_config(s,c)`, `ssh_auth_config_agent(s,c,socket)` | Use the resolved account and [ordered file or local agent identities](identity.md). |
| `ssh_auth_password_tty(s,user)`, `ssh_auth_interactive(s,user)` | Read on the controlling terminal. Opt in separately to a [second factor](mfa.md). |
| `ssh_auth_sk(s,user,key,dev,pin,pin_n,mfa)` | Sign using a [security key](sk.md). Supply the selected device and identity. |
| `ssh_authenticated_user(s)` | Borrow the client login name after successful authentication. |
| `ssh_authenticated(s)` | True only for a live session after login. |
| `ssh_fd(s)` | Borrow the nonblocking socket for polling, or −1 on failure. Avoid direct reads, writes and closes. |
| `ssh_error(s)` | A static diagnostic for a fatal session error, or an empty string on a live session. Check operation results for local errors and ordinary rejections. |
| `ssh_close(s)` | Best-effort disconnect, close, wipe owned buffers and free the session. Returns 0 and accepts a null session. Never reuse a freed handle. |

The client requires host trust before attempting login, reading a private
key through `ssh_auth_key` or contacting an agent. The exchange signature
proves possession of a key. The pin or trust file establishes whose key it
is. There is no automatic trust on first use. Matching `@revoked` entries
take precedence. A rekey must retain the original server key.

[TCP and DNS](net.md) accept numeric IPv4 and IPv6, local hosts and
bounded A/AAAA lookups with TCP fallback. A connection timeout is
1–2147483647 milliseconds. Resolution and TCP connection share a deadline.
The initial SSH handshake, authentication and subsequent key exchanges
use separate deadlines. Blocking channel waits share a deadline across
unrelated control messages until the requested state changes. A streaming
session may stay idle indefinitely. Scheduling, local files and computation
can delay return.

## Working with an authenticated client

* [Commands and terminal sessions](terminal.md) expose `ssh_exec(s,command)`,
  `ssh_shell(s,term)` and `ssh_exec_capture(s,command,out,cap,err,errcap,counts)`.
  They return a remote exit status or −1. Capture uses separate binary
  buffers and two 64-bit counts. A shell handles raw mode, terminal
  restoration and window changes. Remote terminal bytes can contain escapes.
* [SFTP v3](sftp.md) supports recursive trees, verified resume,
  pipelined transfers, directory iteration and metadata. Start with
  `ssh_sftp_open(s)` and close each context with `ssh_sftp_close(f)`
  before releasing the session.
* [Persistent forwarding](tunnels.md) serves local and remote TCP
  listeners and a SOCKS5 proxy on loopback. The [one-shot API](forward.md)
  handles a single connection. Restrict local access and server-side
  destinations. Agent forwarding is unsupported.
* [Routes and keepalives](channels.md) support up to eight independently
  authenticated gateways. [Connection sharing](control.md) gives local
  processes separate commands, shells, PTYs, SFTP and forwarding on one
  authenticated transport, with optional idle expiry.

### Raw channels

With no channel selected, open a channel with `ssh_channel_exec(s,command)`,
`ssh_channel_shell(s,term,cols,rows)`, `ssh_channel_subsystem(s,name)` or
`ssh_channel_direct(s,host,port,origin,origin_port)`. Resize a PTY with
`ssh_channel_resize(s,cols,rows)`. Save the handle from
`ssh_channel_current(s)`, then call `ssh_channel_select(s,0)` before
opening another. Reselect each handle to access its buffers and status.
The [multiplexing guide](channels.md) includes a complete example.

* `ssh_channel_write(s,p,n)` sends all bytes or returns 0. An error may
  follow partial delivery. `ssh_channel_send_eof(s)` ends local output.
* `ssh_channel_read(s,out,capacity,stream)` returns a byte count, 0 at
  drained EOF or −1 on error. Pass an eight-byte destination for `stream`
  to distinguish ordinary data (0) from stderr (1), or 0 to ignore the tag.
* After draining, `ssh_channel_finish(s)` waits for CLOSE and retires the
  channel. `ssh_channel_close(s)` closes early and discards unread data.
  `ssh_exit_status(s)` returns the received status or −1. Read it before changing the selection.
* For event loops use `ssh_channel_pending`, `ssh_channel_take`,
  `ssh_channel_eof`, `ssh_channel_closed` and `ssh_channel_capacity`.
  Call `ssh_channel_pump(s)` for a readable socket or when
  `ssh_channel_queued(s)` signals internally buffered traffic. One pump
  handles one message or transport event. A partial packet or key
  exchange can block until its deadline. See [the terminal loop](terminal.flex).

Packets carry at most 32 KiB of channel data. The local receive window
is 256 KiB. Only consuming received bytes restores credit. Interleave
reads and writes for sustained bidirectional transfers so both sides can
replenish their windows. The transport can buffer up to one maximum wire
packet while a write is blocked, plus 2 MiB of authenticated messages
that cross a rekey.

`ssh_epoch(s)` counts completed exchanges. Automatic rekeying checks
each direction at packet boundaries during activity, with thresholds of
1 GiB, 8,388,608 packets, one hour or an approaching GCM or ChaCha
counter limit.
`ssh_set_rekey_limit(s,bytes)` selects an earlier byte threshold from
16384 through 1073741824. A threshold can be crossed by an in-flight
packet. `ssh_rekey(s)` requests a fresh exchange after authentication.
Process queued input and finish any closing channel first.

## Embed a server

The [echo example](examples/echo-server.flex) accepts one IPv4 loopback
connection and only the application operations `ping` and `echo`. Run
`echo-server PORT HOST_KEY USER AUTHORIZED_PUBKEY` with a plain Ed25519
host key and a single trusted user public-key file. Port 0 selects a free
port. The service prints the bound port before accepting.

1. Pass a connected socket, a 32-byte host seed and a timeout to
   `ssh_server_fd(fd,host_seed,timeout_ms)`. It consumes the descriptor
   on all outcomes. The session keeps a private copy of the seed for
   rekeys. The caller can wipe its copy after the call.
2. Require `ssh_server_auth(s,user,pub)` with the exact username and raw
   authorized public key. An unsigned key query cannot authenticate.
3. `ssh_server_request(s,allow_pty)` returns 1 for exec, 2 for shell,
   3 for subsystem or 0 on failure. Inspect `ssh_server_command(s)`
   and, if permitted, `ssh_server_terminal(s)`, `ssh_server_columns(s)`
   and `ssh_server_rows(s)`. Strings are borrowed until channel release.
   PTY acceptance records terminal metadata. The host application supplies
   the actual service and decides which requests to allow.
4. Call `ssh_server_reply(s,accept)`. On refusal, call
   `ssh_channel_close(s)` to drain the acknowledgement before reuse,
   or end the session. Some clients disconnect immediately on refusal.
   On acceptance, use the channel I/O functions, `ssh_server_stderr` and
   `ssh_server_exit(s,code)`. Close the session when finished.

No system account, local command execution, filesystem or forwarding
service is made available automatically. Treat all peer requests as
untrusted input and enforce application permissions explicitly.

## Check the implementation

```sh
FLEXSCRIPT=build/stage2 tests/ssh/run.sh
INTEROP=1 FLEXSCRIPT=build/stage2 tests/ssh/run.sh
ARM64_INTEROP=1 FLEXSCRIPT=build/stage2 tests/ssh/run.sh
FIDO_INTEROP=1 FLEXSCRIPT=build/stage2 tests/ssh/run.sh
```

The [runner](../../tests/ssh/run.sh) builds and exercises both native
compiler pipelines with an empty executable search path for native tests.
It checks ELF dependencies, segment permissions and the non-executable
stack when `readelf` is available and runs the
[checked source contracts](proofs/README.md). Set `PROOFS=0` to run
the tests alone. Native checks need Linux socketpairs, loopback and PTYs.
The runner also builds the launcher, checked worker and static Git client.
Use a compiler built from this checkout for extensions with annotated imports. The
optional ARM64 checks require QEMU and the tools listed in the [ARM64
guide](arm64.md). `FIDO_INTEROP=1` runs the [CLI security-key fixture](../../tests/ssh/cli_sk.py)
with OpenSSH, Python's `cryptography` package and a virtual authenticator.
This checks Ed25519 and P-256, touch, PIN and built-in verification through
the public offer and signature code. It does not exercise a physical device.

`INTEROP=1` also connects the two native examples with an empty `PATH`
and tests each side against OpenSSH. Run it as an unprivileged user
with Python 3, `ssh`, `sshd`, `ssh-keygen`, `ssh-agent` and `ssh-add`
available. With `git` and `git-shell` installed the suite also tests
[Git operations on disposable repositories](../../tests/git/ssh.py).
The sandbox tests need Linux seccomp and procfs. These tests
cover forced key exchange, cipher and compression negotiation across
rekeys, host and user certificates, independent jump host trust,
multiple channels, forwarding, shared commands, SFTP resume, terminal
restoration and authentication. They use temporary identities, private
configuration, ephemeral ports and loopback. When IPv6 loopback is available, both
`::1` and `[::1]` are checked against the same hashed host entry, followed
by a revocation check. The tests leave the user's SSH configuration
and system services alone.

Treat this as a new implementation with a deliberately small protocol
profile. The contracts and interoperability tests cover specific
properties. Full protocol security, timing resistance, physical erasure
and the emitted machine code still need independent review. Rebuild the
examples with the [hardened Linux x86-64 compiler](../../docs/native-elf.md)
to get separate executable and writable pages, a non-executable stack,
position-independent code and stack guards. The binaries remain static.
