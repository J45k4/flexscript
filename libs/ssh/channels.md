# Sharing an SSH transport

One authenticated client can own up to 32 simultaneous channels. A
single caller serializes access to the connection. Each channel has
its own send credit, receive window, stdout and stderr queue, EOF,
close state and exit status. Polling, encryption, key exchange and
keepalives belong to the transport. A fatal transport error ends all
of its channels.

For separate local processes, use a [foreground or detached control master](control.md).
For a TCP listener, use [persistent forwarding](tunnels.md). Both use
the same in-process channel implementation.

## Select and release channels

Opening a channel selects it. Save its handle with
`ssh_channel_current(s)`, then call `ssh_channel_select(s,0)` to
deselect it before opening another. A handle belongs to one session.
The transport owns the storage even while a channel is deselected.
The client rejects stale handles and never reuses a local channel ID
on the same connection. Selecting an invalid handle leaves the
current selection intact.

This example opens two commands with no output. It waits for the second
first. The caller must close the connection on every outcome, including
an early failure that leaves channels registered.

```flex
import "ssh";

fn two_commands(s) {
    if !ssh_channel_exec(s,"exit 17") || !ssh_channel_send_eof(s) {return 0;}
    let first=ssh_channel_current(s);
    if !first || !ssh_channel_select(s,0) {return 0;}
    if !ssh_channel_exec(s,"exit 23") || !ssh_channel_send_eof(s) {return 0;}
    if !ssh_channel_finish(s) || ssh_exit_status(s)!=23 {return 0;}
    return ssh_channel_select(s,first) && ssh_channel_finish(s) && ssh_exit_status(s)==17;
}
```

For commands that produce output, drain it before finishing. The
[three-command test](../../tests/ssh/multiplex.flex) demonstrates binary
streams, stderr, independent exits and rekey. An [SFTP context](sftp.md)
remembers its own channel. Reselect that handle before operating on it.

| Call | Contract |
| --- | --- |
| `ssh_channel_exec(s,command)` | Run an exec request without a terminal. |
| `ssh_channel_shell(s,term,cols,rows)` | Request a terminal and a shell. |
| `ssh_channel_session(s,command,term,cols,rows)` | A null command selects a shell. A null terminal name disables the PTY and ignores dimensions. |
| `ssh_channel_subsystem(s,name)` | Start a subsystem such as `sftp`. |
| `ssh_channel_direct(s,host,port,origin,origin_port)` | Wait for a direct TCP channel. |
| `ssh_channel_direct_start(s,host,port,origin,origin_port)` | Send OPEN and leave the channel selected while waiting for the peer. |
| `ssh_channel_open_state(s)` | −1 without a selection, 0 opening, 1 open, 2 refused. Also check EOF and close state. |
| `ssh_channel_send_eof(s)` | End the local write direction and keep reading. |
| `ssh_channel_finish(s)` | Wait for CLOSE on a drained channel. A pending queue prevents release. Read the exit status before changing the selection. |
| `ssh_channel_close(s)` | Discard unread output, send CLOSE and wait for the other end. |
| `ssh_channel_abort(s)` | Abandon the selection immediately. Keep pumping until any pending OPEN or CLOSE handshake retires its slot. |

Both synchronous close operations wait for a pending OPEN to resolve.
A refused OPEN releases its slot immediately. On an accepted channel,
`finish` expects the peer to close after its data drains. Send EOF first
if the peer is waiting for input, or use `close` to discard the stream.

## Pump a connection

1. Inspect the selected channel with `ssh_channel_pending(s)`,
   `ssh_channel_capacity(s)`, `ssh_channel_eof(s)` and
   `ssh_channel_closed(s)`. A channel can have unread data after CLOSE.
2. Use `ssh_channel_take(s,out,capacity,stream)` to consume already
   buffered bytes. Supply an eight-byte stream result for stdout (0) or
   stderr (1), or pass 0. Only consumption restores credit. For blocking
   reads use `ssh_channel_read(s,out,capacity,stream)`.
3. `ssh_channel_try_write(s,p,n)` sends up to one packet, returns 0
   when it needs input or credit, and −1 on failure. A positive result
   is the length of the consumed prefix. Advance by that amount only.
   `ssh_channel_write` waits to send the entire span. A failed transfer
   can have already sent a prefix.
4. Process `ssh_channel_queued(s)` before waiting for socket readability.
   Call `ssh_channel_pump(s)` once per buffered or readable event.
   It routes the next message by recipient ID even when no channel is
   selected. Check blocked channels again after each pump.
5. Check every return value. Close the connection after a fatal failure.

Each channel advertises a 256 KiB receive window and a 32 KiB maximum
payload. A slow consumer can exhaust its own window. Interleave both
directions of large transfers. Socket packet I/O and rekey use synchronous
deadlines, so a stalled transport can delay other streams. These APIs
do not create background threads or give every call a nonblocking bound.

## Keepalives

`ssh_set_keepalive(s,interval_ms,count_max)` configures an authenticated
client. Use an interval of 0 to disable or 1–2147483647 milliseconds to
enable. The count must be 1–1000. Change the settings only when no probe
reply is outstanding.

The terminal, tunnel, sharing and jump relay loops service timers.
A custom event loop calls `ssh_keepalive_tick(s)` before polling and
uses `ssh_keepalive_wait(s,ms)` to shorten its timeout. Pass −1 for an
otherwise indefinite wait. Pump ready and already queued input, then
recheck the timer. Tick returns 0 on a fatal error, including an unanswered
probe limit. Blocking operations have their own timeouts.

Authenticated incoming events postpone the next probe. Each idle
interval can send one `keepalive@openssh.com` request. Success and
failure replies both show that the peer responded. Global replies carry
no ID, so the client retires probes in order before applying a listener
reply. It suspends new probes during a listener operation.

## Jump hosts

Use `-J edge,gateway` or [configure a route](config.md) with
`ProxyJump`. The client resolves all aliases before connecting, including
any gateways configured on those aliases. A route may have up to eight
gateways. Repeated host and port pairs, cycles, and a gateway with the
same endpoint as the destination are errors. A failed route never falls
back to a direct connection.

For a library client, resolve the destination configuration `c` first.
Use the same home directory, local username and configuration file
selection when creating the route. This example requires `BatchMode yes`
on the destination, which also disables prompts on all gateways. Every
endpoint needs its own trusted host entry and an authorized file identity.

```flex
import "ssh";

fn run_route(r) {
    let s=ssh_route_open(r);
    let i=0;
    while s {
        let endpoint=ssh_route_config(r,i);
        if !ssh_verify_host(s,ssh_config_known(endpoint)) || !ssh_auth_config(s,endpoint) {return -1;}
        if i==ssh_route_count(r) {return ssh_exec(s,"uname -a");}
        s=ssh_route_next(r);
        i=i+1;
    }
    return -1;
}

fn route_command(c,home,local_user,file) {
    if !ssh_config_batch(c) {return -1;}
    let r=ssh_route_new(c,home,local_user,file);
    if !r {return -1;}
    let status=run_route(r);
    if !ssh_route_free(r) {return -1;}
    return status;
}
```

`ssh_route_count(r)` counts gateways. The final index is the destination,
including index 0 on a direct route. The route borrows the destination
configuration and owns the gateway configurations. Keep `c` alive until
after `ssh_route_free(r)`. All returned session pointers are borrowed.
Treat the old session as consumed when calling `ssh_route_next(r)`, even
on failure. The route checks for an authenticated client with the configured
username before advancing. Each new session awaits independent host
verification. Free the route on every outcome to close the last session
and reap relays in reverse order.

### Single gateway primitive

`ssh_jump_open(hop,host,port,timeout_ms)` **consumes** an authenticated,
exclusively owned gateway connection, even on failure. The gateway must
allow a direct TCP channel to the destination. The helper is a fork of
the current native process. It keeps only the gateway socket and one
private socketpair endpoint. The parent performs another signed SSH
exchange through the other endpoint. No local command or forwarded
agent is involved.

```flex
import "ssh";

fn through_gateway(hop,host,known,user,identity) {
    let j=ssh_jump_open(hop,host,22,15000);
    if !j {return -1;}
    let s=ssh_jump_session(j);
    let status= -1;
    if ssh_verify_host(s,known) && ssh_auth_key(s,user,identity,0,0) {
        status=ssh_exec(s,"uname -a");
    }
    if !ssh_jump_close(j) {return -1;}
    return status;
}
```

`ssh_jump_session(j)` returns a borrowed destination **awaiting trust**.
Check its host key independently and log in separately. Use only
`ssh_jump_close(j)` to close the destination and reap the helper.
The helper inherits a private memory snapshot of the caller. Use a
single-threaded process with the default SIGCHLD disposition, no other
child waiters, and no unrelated secrets in memory. Load destination
credentials after the fork. Linux must support `close_range`, parent
death signals and socketpairs. These requirements also apply to each
gateway of a configured route.

The [channel](proofs/multiplex.flex), [jump](proofs/jump.flex) and
[route](proofs/route.flex) proofs cover selected source properties.
The [CLI tests](../../tests/ssh/cli.py) and [route tests](../../tests/ssh/routes.py)
exercise independent host verification, changed keys, cyclic routes
and sharing through two OpenSSH gateways.
