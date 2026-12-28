# Share one authenticated SSH connection

Import `"ssh/control.flex"` on native Linux. A [master](control.flex) owns
one authenticated SSH client connection. Each [local client](control-client.flex)
opens a private Unix socket. Commands, shells and SFTP sessions get separate
RFC 4254 channels. Forwarded connections use their own channels on the
same transport. Only the master needs host trust material and credentials.

## Use the CLI

Choose a private directory you own, typically mode `0700`. Every process
with your local UID can use this socket as the authenticated remote user.

```sh
sock="$HOME/.ssh/work.sock"
flexssh -MN -S "$sock" -o ControlPersist=5m work
flexssh -S "$sock" -O check work
flexssh -S "$sock" work uname -a
flexssh -S "$sock" work
flexssh -S "$sock" -t work top
flexssh -S "$sock" --get -r --resume --pipeline 8 work reports ./reports
flexssh -S "$sock" -N -L 8080:localhost:80 work
flexssh -S "$sock" -O exit work
```

The forwarding command stays in the foreground until interrupted. The last
command stops new clients and lets active ones drain. Without persistence,
`-MN -S "$sock" work` runs the master in the foreground. With
`ControlPersist=yes` it stays available in the background until stopped,
terminated or disconnected. A duration starts a fresh idle interval when
the last active client leaves.

To start a master on demand, set `ControlMaster auto`, `ControlPath` and
optionally `ControlPersist` for the host in the [client configuration](config.md).
Auto mode attempts creation only for a missing leaf in an eligible directory.
A stale socket, symlink, permission error or destination mismatch fails
closed. If two starts race, only one can publish the socket. An operation
that fails may already have run remotely. The control client never retries
it. Use `-S none` for an independent connection. See the [CLI guide](cli.md).

## Library interface

| Call | Result |
| --- | --- |
| `ssh_control_master(s,path,user)` | Run in the foreground indefinitely. Return 1 after clean shutdown, 0 on failure |
| `ssh_control_serve(s,path,user,idle_ms,notify)` | Run with explicit idle policy and optional startup notification. Same return convention |
| `ssh_control_fork()` | −1 on failure, 0 in the parent after readiness, or a notification descriptor ≥3 in the child |
| `ssh_control_absent(path)` | 1 only for a missing leaf in a checked directory |
| `ssh_control_check(path,host,port,user)` | 1 if a matching master responds, otherwise 0 |
| `ssh_control_stop(path,host,port,user)` | 1 if a matching master acknowledges that it stopped listening, otherwise 0 |
| `ssh_control_exec(path,host,port,user,command)` | Non-PTY command. Remote unsigned 32-bit exit status or −1 on failure |
| `ssh_control_terminal(path,host,port,user,command,term)` | Command or shell with optional PTY. Same status convention |
| `ssh_control_sftp_open(path,host,port,user)` | An ordinary SFTP client handle or 0 on failure |

Give the master exclusive use of an authenticated SSH client session with
no other channels or listeners. The caller retains ownership and must
close the connection or its enclosing route after the master returns.
The master compares `user` with `ssh_authenticated_user(s)` before opening
the socket. Every new client must match that login, the session's original
host bytes and the numeric port. IPv6 brackets are removed as in
`ssh_client_fd`. All other spelling differences, including DNS aliases,
are significant. Use the same resolved destination in each process.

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

fn shell(path,host,port,user) {
    return ssh_control_terminal(path,host,port,user,0,"xterm-256color");
}

fn resume_tree(path,host,port,user,remote,local) {
    let f=ssh_control_sftp_open(path,host,port,user);
    if !f {return 0;}
    let ok=ssh_sftp_download(f,remote,local,1,1,8);
    return ssh_sftp_close(f) && ok;
}
```

### Background startup and idle expiry

Call [`ssh_control_fork`](control-daemon.flex) **before** opening SSH or
creating jump helpers. Use a single-threaded native process with default
SIGCHLD disposition, no competing waiters and descriptors 0, 1 and 2 open.
The caller reaps a short-lived intermediate child. The future master
authenticates, owns all jump helpers and eventually reaps them through
the ordinary route cleanup. Keep the startup branches separate.

1. In the child, connect, verify the host and authenticate. If login fails,
   exit the child so the notification descriptor closes. On success, pass
   that descriptor to `ssh_control_serve`. It consumes the descriptor.
   Close the route or session on return and exit the child.
2. In the parent, a negative result means startup failed. After a zero
   result, submit the desired client operation once or return success
   for a master-only start.

Login prompts can still use the controlling terminal. Before serving, the
child calls `setsid`, redirects all three standard descriptors to
`/dev/null` and closes unrelated inherited descriptors with `close_range`.
It publishes the checked listener, sends a readiness byte on the private
socketpair, waits for confirmation and rechecks the published endpoint.
Only then does it start the idle clock and send the final acknowledgement.
It dispatches no client request before that exchange succeeds. The parent
waits up to ten minutes for initial readiness, including login. Confirmation
and the final reply use 15-second deadlines. A failed handshake retires the
listener.

For a foreground caller, pass `notify=-1`. Standard descriptors and unrelated
file descriptors then remain unchanged. The library uses these idle settings.

| `idle_ms` | Lifetime |
| --- | --- |
| `0` | Unlimited, also used for `ControlPersist=yes` |
| Positive | Milliseconds since startup or the last active operation drained |
| `-1` | Allow 30 seconds for the first operation, then exit as soon as the last active client drains. Used for automatic startup without persistence |

A command, shell, SFTP session or forwarding group with a registered
listener counts as active. Idle time uses the monotonic clock. Checks,
pending handshakes, empty groups and SSH keepalives never extend it.

### Terminal and files

Pass a null `command` for a shell. Pass a null `term` to disable the PTY,
or a nonempty terminal name to request one. The client waits for acceptance
before reading stdin or entering raw mode. It uses the [terminal](terminal.md)
signal guard, temporary nonblocking I/O and saved Linux termios. A resize
uses SIGWINCH and a 500 ms fallback check. Redirected input skips raw mode
and dimensions can come from stdout. The client continues sending resize
requests after input EOF. OpenSSH can close its PTY write descriptor at
EOF and ignore later size changes. Keep stdin open when these matter.
The client restores the terminal before unblocking signals. Keep descriptors
0, 1 and 2 open and exclusively owned during the call. A PTY usually merges
stdout and stderr at the server. Missing numeric exit status, malformed
replies, local I/O errors and transport loss return −1.

The [SFTP adapter](control-stream.flex) exchanges ordered subsystem bytes.
The master only requests the fixed `sftp` subsystem. The client constructs
and validates SFTP packets, opens local files, traverses directories and
verifies resume prefixes. Relative local paths resolve in the **client's**
working directory. Use the same [SFTP API](sftp.md) for metadata, recursive
transfers, pipelining and resume. Always call `ssh_sftp_close`. A clean close
sends EOF and requires a zero exit status without extra stdout. Sending a
packet, receiving a new data record and finishing a stream each use a
30-second local deadline. The transfer as a whole has no fixed deadline.

### Forwarding groups

A [group](control-tunnels.flex) belongs to one control connection. Each
successful add creates a listener on the master machine for local or SOCKS
forwarding, or on the server for remote forwarding. Listener binds stay on
IPv4 loopback. A remote forward's target is resolved on the master at
registration. The [forwarding policy](tunnels.md) and server permissions
still apply.

| Call | Result |
| --- | --- |
| `ssh_control_tunnels_new(path,host,port,user)` | Group handle or 0 |
| `ssh_control_tunnels_add(t,kind,port,host,target_port)` | Assigned port or 0. Use kind 1 for local, 2 for remote or 3 for SOCKS5 with both target arguments zero. Port 0 requests an assigned port |
| `ssh_control_tunnels_run(t)` | Wait for interruption or connection loss. Return 1 for a handled interruption |
| `ssh_control_tunnels_terminal(t,command,term)` | Attach one command or shell on the same connection. Return its status or −1 |
| `ssh_control_tunnels_free(t)` | Release the handle and any remaining listeners. Return 1 on success |

Add one or more rules, run either the forwarding-only or the terminal
operation, then free the group on every path. A terminal consumes its
group connection. The master releases those listeners before sending its
exit status. An explicit release waits for acknowledgement. On disconnect
the master also cancels the group's listeners and aborts its relays. A
failed remote cancellation ends the shared transport to avoid leaving an
unowned listener.

## Trust and lifetime

* **Every process running as the same local user can run commands as the
  authenticated remote user.** Choose a trusted local filesystem and
  private directory, normally mode `0700`. Keep that directory stable.
  The local Unix protocol has no encryption or separate password.
* Use an existing parent directory owned by the effective UID with owner
  search permission and no group or other permissions. Supply a nonempty
  filesystem path of at most 107 bytes before the NUL. The [socket code](control-socket.flex)
  opens each directory without following symlinks. It needs Linux procfs
  at `/proc/self/fd` to address pinned directories and socket inodes.
* The master binds a random temporary name with mode `0600`, verifies it,
  listens, then publishes with `renameat2(RENAME_NOREPLACE)`. A umask
  removing owner read or write permission prevents publication. Existing
  names, even dead sockets, are never taken over. Both endpoints require
  an owner-only, singly linked `0600` socket and check `SO_PEERCRED` for
  the same effective UID and a positive peer PID.
* On shutdown the master checks the pinned parent and rechecks the
  original device, inode, mode, owner and link count before unlinking
  relative to that directory. A replacement entry is left alone. Linux
  has no atomic compare-and-unlink, so processes sharing the UID must
  also be trusted during cleanup. Crashes, `SIGKILL` or filesystem errors
  can leave a stale name. Inspect it and confirm the old master is gone
  before removing it yourself.
* Stop closes the listener and drains active clients. A forwarding-only
  group keeps the draining master alive until released. A caught
  interrupt or termination signal aborts active channels. A disconnected
  client closes its own channel. Remote work may continue after disconnect.

## Protocol and limits

This is the private Flexscript `FS1` protocol. OpenSSH can serve as the
remote SSH peer. Its local multiplexing protocol is incompatible with
this socket. The implementation uses native Linux system calls without a
local shell, external SSH process, descriptor passing or additional libraries.

Each `AF_UNIX` / `SOCK_SEQPACKET` record contains exactly one [frame](control-record.flex).
It starts with the three ASCII bytes `FS1`, a one-byte type, and an unsigned
big-endian 32-bit body size. The size excludes this eight-byte header.
All integers and string lengths below are unsigned big-endian 32-bit values.
A string is a byte count followed by that many bytes without a terminator.
The [destination](control-wire.flex) is a port followed by host and username
strings. Each name occupies 1–255 bytes. Ports range from 1 to 65535.

| Type | Direction | Body |
| --- | --- | --- |
| 1 | Client to master | Destination and a nonempty command string |
| 2, 3 | Client to master | Check or stop. Destination and an empty string |
| 4, 5 | Client to master | 1–32768 stdin bytes, or empty EOF |
| 6, 7 | Master to client | 1–32768 stdout or stderr bytes |
| 8 | Master to client | Exit status, exactly four bytes |
| 9 | Client to master | Shell without PTY. Destination and an empty string |
| 10 | Client to master | Destination, columns, rows, terminal string and command string. Empty command selects a shell |
| 11 | Client to master | SFTP. Destination and an empty string. Types 4–8 then carry subsystem traffic |
| 12 | Client to master | PTY resize. Columns and rows |
| 13 | Client to master | Open a forwarding group. Destination and an empty string |
| 14 | Group to master | Add a listener. Kind, requested port, target port and target host string |
| 15 | Group to master | Release an unattached group. Empty body |
| 129–131, 137–139, 141, 143 | Master to client | Empty acknowledgement of the corresponding type plus 128 |
| 142 | Master to group | Assigned listener port |

Command text has at most 32768 bytes. Terminal names occupy 1–255 bytes.
Neither may contain a NUL. Both dimensions must be in 1–65535. After
input EOF a PTY can still send resize events. A forwarding group can
transition to a type 1, 9 or 10 request only for the same destination.
The largest PTY request occupies 33569 bytes. A malformed request or
refusal closes the socket without acknowledgement.

The master holds up to 33 local clients including pending requests and
up to 32 live SSH channels in total. The server may apply a lower session
limit. Each forwarding group has at most 16 listeners and 24 relay clients.
The transport supports eight remote listeners in total. An idle new
client has five seconds to submit a request. The client uses a 15-second
handshake deadline. Commands have no separate runtime limit. Each active
row holds one bounded stdin slot and one output record in addition to the
SSH receive window. The poll loop processes traffic for all channels and
honors SSH keepalive deadlines. Opening a channel, registering or cancelling
a listener, SSH packet I/O and rekey can block the loop up to their own
timeouts. A check confirms the local master is responsive without
requesting a fresh remote round trip.

## Checks

The [source contracts](proofs/control.flex) cover admission gates, frame
and workspace bounds, 32-bit exit status decoding, idle timers, stream
slices and selected scheduling decisions. They make no claim about the full
parser, kernel behavior, peer progress, filesystem races, generated machine
code or complete SSH protocol.

The [offline tests](tests/control.flex) cover boundary values and malformed
frames. The [loopback test](../../tests/ssh/control.py) builds both native
pipelines and uses temporary OpenSSH peers, Unix sockets and PTYs. It
checks a single authentication across overlapping operations, terminal
restoration and resize, recursive SFTP with verified resume, concurrent
forwarding groups, keepalives, rekey, mismatched destinations, idle expiry,
background startup, descriptor cleanup and renamed directories. It also
checks bracketed IPv6 on hosts with IPv6 loopback.

Run from the repository root as an unprivileged user with a current compiler,
`ssh-keygen` and the system `sshd`.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
"$compiler" verify libs/ssh/proofs/control.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
python3 -B tests/ssh/control.py "$compiler"
```
