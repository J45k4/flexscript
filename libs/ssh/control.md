# Share one authenticated SSH connection

Import `"ssh/control.flex"` on native Linux. A foreground [master](control.flex)
owns one authenticated SSH client connection. Each [local client](control-client.flex)
opens a private Unix socket for one request. Concurrent commands get separate
RFC 4254 session channels, stdin, stdout, stderr and exit status. Only the
master connects to the SSH server, checks host trust and authenticates.

| Call | Result |
| --- | --- |
| `ssh_control_master(s,path,user)` | 1 after a clean stop or handled termination, 0 on failure |
| `ssh_control_exec(path,host,port,user,command)` | Remote unsigned 32-bit exit status, or −1 on failure or missing status |
| `ssh_control_check(path,host,port,user)` | 1 if a matching master acknowledges the request, otherwise 0 |
| `ssh_control_stop(path,host,port,user)` | 1 if the matching master acknowledges that it stopped listening, otherwise 0 |

Use the master call for foreground `-M -S path -N` operation. Give it exclusive
use of an authenticated client session with no other channels or listeners.
The caller retains ownership and must call `ssh_close(s)` afterwards. Keep
the program in the foreground and run the other operations in separate
processes. They need only the socket path and exact destination.

```flex
import "ssh/control.flex";

fn serve(path,host,port,user,known,key) {
    let s=ssh_connect_known(host,port,known,15000);
    if !s {return 0;}
    let ok=ssh_auth_key(s,user,key,0,0) && ssh_set_keepalive(s,30000,3)
        && ssh_control_master(s,path,user);
    ssh_close(s);
    return ok;
}

fn run(path,host,port,user) {
    return ssh_control_exec(path,host,port,user,"cat");
}
```

The master compares `user` with `ssh_authenticated_user(s)` before opening
the socket. Every request must match that login, the session's original
host bytes and the numeric port. IPv6 brackets are removed as in
`ssh_client_fd`. All other spelling differences, including DNS aliases,
are significant. Use the same resolved configuration in each process.
The client never retries a command, dials a new destination or falls back
to a fresh connection. A failed operation may already have run remotely.

## Trust and lifetime

* **Every process running as the same local user can run commands as the
  authenticated remote user.** Choose a trusted local filesystem and
  private directory, normally mode `0700`. Keep that directory stable.
  The local Unix protocol has no encryption or separate password.
* Use an existing parent directory owned by the effective uid with owner
  search permission and no group or other permissions. Supply a nonempty
  filesystem path of at most 107 bytes before the NUL. The [socket code](control-socket.flex)
  opens each directory without following symlinks. It needs Linux procfs
  at `/proc/self/fd` to address pinned directories and socket inodes.
* The master binds a random temporary name with mode `0600`, verifies it,
  listens, then publishes with `renameat2(RENAME_NOREPLACE)`. A umask
  removing owner read or write permission prevents publication. Existing
  names, even dead sockets, are never taken over. Both endpoints require
  an owner-only, singly linked `0600` socket and check `SO_PEERCRED` for
  the same effective uid and a positive peer pid.
* On shutdown the master checks the pinned parent and rechecks the
  original device, inode, mode, owner and link count before unlinking
  relative to that directory. A replacement entry is left alone. Linux
  has no atomic compare-and-unlink, so processes sharing the uid must
  also be trusted during cleanup. Crashes, `SIGKILL` or filesystem errors
  can leave a stale name. Inspect it and confirm the old master is gone
  before removing it yourself.
* Stop closes the listener and drains active commands. A caught
  interrupt or termination signal aborts active channels. A disconnected
  local client closes its own channel. None of these guarantees that
  remote work already started has stopped.

## Protocol and limits

This is the private Flexscript `FS1` protocol. OpenSSH can serve as the
remote SSH peer. Its local multiplexing protocol is incompatible with
this socket. The implementation uses native Linux system calls without a
local shell, external SSH process, descriptor passing or additional libraries.

Each `AF_UNIX` / `SOCK_SEQPACKET` record contains exactly one [frame](control-wire.flex).
It starts with the three ASCII bytes `FS1`, a one-byte type, and an unsigned
big-endian 32-bit body size. The size excludes this eight-byte header.
All integers and string lengths below are unsigned big-endian 32-bit values.
A string is a byte count followed by that many bytes without a terminator.

| Type | Direction | Body |
| --- | --- | --- |
| 1, 2, 3 | Client to master | Exec, check or stop. Port followed by host, username and command strings |
| 129, 130, 131 | Master to client | Empty acknowledgement corresponding to the accepted request |
| 4 | Client to master | 1–32768 raw stdin bytes |
| 5 | Client to master | Empty stdin EOF |
| 6, 7 | Master to client | 1–32768 raw stdout or stderr bytes |
| 8 | Master to client | Exit status, exactly four bytes |

Host and username each occupy 1–255 bytes. Ports range from 1 to 65535.
Exec requires 1–32768 command bytes without a NUL. Check and stop require
an empty command. The largest request occupies 33302 bytes. An invalid
request or refusal closes the socket without an acknowledgement. Only
an accepted exec continues after acknowledgement. The client then reads
fd 0, writes fds 1 and 2, and drains queued output before returning a
status. Data can contain any bytes. An exit signal without a numeric
status, a malformed reply, local I/O error or transport loss fails the call.

The master holds up to 33 local clients including pending requests and
up to 32 live SSH channels. The server may apply a lower session limit.
An idle new client has five seconds to submit a request. The client uses
a 15-second handshake deadline. Commands have no separate runtime limit.
Each active row holds one bounded stdin slot and one output record in
addition to the SSH receive window. The poll loop processes traffic for
all channels and honors SSH keepalive deadlines. Opening a channel,
SSH packet I/O and rekey can block the loop up to the transport's own
timeouts. A check confirms the local master is responsive without
requesting a fresh remote round trip.

Only non-PTY exec is supported. The socket cannot request a shell, PTY,
agent forwarding, subsystem, tunnel or a different login. The exec client
uses the same temporary nonblocking standard-I/O flags and signal guard
as the [terminal front end](terminal.md). Keep the standard descriptors
open and exclusively owned during the call.

## Checks

The [source contracts](proofs/control.flex) check the admission gates,
frame and workspace bounds, 32-bit exit status decoding and scheduling
decisions. They make no claim about the full request parser, kernel behavior,
peer progress, filesystem races, generated machine code or complete SSH protocol.
The [offline tests](tests/control.flex) cover boundary values and malformed
frames. The [loopback test](../../tests/ssh/control.py) uses a disposable
OpenSSH server, checks a single authentication across multiple processes,
and exercises overlapping commands, binary traffic, slow clients,
keepalives, rekey, mismatched destinations, renamed directories and safe
shutdown. It also checks bracketed IPv6 on hosts with IPv6 loopback.

Run from the repository root as an unprivileged user with a current compiler,
`ssh-keygen` and the system `sshd`.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
"$compiler" verify libs/ssh/proofs/control.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
python3 -B tests/ssh/control.py "$compiler"
```
