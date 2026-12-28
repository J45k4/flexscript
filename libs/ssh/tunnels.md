# Persistent SSH forwarding

Import `"ssh/tunnels.flex"` on native Linux. A tunnel set borrows an
authenticated SSH client session and owns the listeners and relays it
creates. It can share the connection with an interactive session or run
by itself. For the one-client API with an externally owned listener, see
[forwarding one connection](forward.md).

| Kind | Listener | Destination |
| --- | --- | --- |
| 1 (`-L`) | Client, `127.0.0.1` | SSH server connects to the configured host and port |
| 2 (`-R`) | SSH server, requested on `127.0.0.1` | Client connects to the configured host and port |
| 3 (`-D`) | Client, `127.0.0.1` | SSH server connects to the destination in each SOCKS5 CONNECT |

For example, the following function makes a service on the server's
loopback port 8080 available locally on port 18080. It also starts a
local SOCKS proxy on port 1080. The caller still owns `s` on return.

```flex
import "ssh/tunnels.flex";

fn serve(s) {
    let t=ssh_tunnels_new(s);
    if !t {return 0;}
    let ok=ssh_tunnels_add(t,1,18080,"127.0.0.1",8080)
        && ssh_tunnels_add(t,3,1080,0,0)
        && ssh_tunnels_run(t);
    return ssh_tunnels_free(t) && ok;
}
```

For a remote listener, `ssh_tunnels_add(t,2,0,"127.0.0.1",8080)`
requests an available loopback port on the SSH server and returns that
port. The target in this example is on the **client's** loopback interface.

## Listener ownership and limits

* `ssh_tunnels_new(s)` returns a new set or zero. Serialize access to
  the session. Keep it alive until after `ssh_tunnels_free(t)`.
* `ssh_tunnels_add(t,kind,port,host,target_port)` returns the assigned
  port or zero on failure. Port 0 asks the listening system for an
  ephemeral port. Otherwise use 1–65535. A failed addition leaves
  previously added rules intact if the SSH session is still live.
* For `-L`, supply 1–255 printable ASCII bytes without spaces in a
  NUL-terminated host and a destination port in 1–65535. Use a bare IPv6
  literal. The tunnel set copies the name and forwards it for server-side
  resolution on each connection. The SSH request includes the accepted
  client's actual loopback address and port.
* For `-R`, use the same destination port range. Registration can block
  on the SSH request and on [local name resolution](net.md). Numeric
  IPv4, IPv6, bracketed IPv6 and hostnames are supported. Up to 16 local
  addresses are retained for the rule's lifetime. Recreate it to pick
  up DNS changes. Each incoming SSH channel must match a registered
  loopback listener. The channel is confirmed only after a local TCP
  connection succeeds. Other relays can proceed during that connect.
* For `-D`, pass 0 or an empty string as the host and 0 as the target
  port. Supported requests use SOCKS5 with no authentication, CONNECT,
  and an IPv4 address, IPv6 address or ASCII DNS name. Domain requests
  are validated here and resolved on the server. BIND, UDP ASSOCIATE
  and other methods are refused. Success follows SSH channel confirmation.
  The reply uses `0.0.0.0:0` because SSH does not report the outgoing
  socket's bound endpoint.
* Each set supports 16 rules and 24 simultaneous clients, counting
  incomplete SOCKS handshakes and pending channel opens. The session
  permits 8 remote listeners and 32 channels in total, shared with
  commands, file transfers and channels still closing. Excess connections
  are refused. Setup uses the session timeout from acceptance through
  the handshake. Established relays can stay idle indefinitely.

**Treat loopback access as a capability.** Other processes able to reach
the listener can use the tunnel. A SOCKS client can choose destinations
within the SSH server's forwarding policy. Restrict destinations on the
server and trust that server to honor the requested loopback binding.
OpenSSH's `GatewayPorts yes` can override a client's bind-address request.

## Running and stopping

`ssh_tunnels_run(t)` serves a nonempty set until HUP, INT, QUIT or TERM
(return 1) or a fatal error (return 0). It uses a signal descriptor and
restores the original signal mask. Signals already blocked by the caller
are excluded. The loop polls all listeners and active endpoints, services
SSH keepalives and pumps incoming packets. A rejected request, failed
target, client disconnect or expired setup ends only that relay.

Call `ssh_tunnels_free(t)` on all paths. This closes the local sockets,
abandons the set's channels, requests cancellation of its remote listeners
and releases memory. It returns 1 for successful cleanup and 0 on failure.
An SSH cancellation can wait for a server reply. Close the SSH session
if cancellation fails. In-flight data may be lost on forced teardown.

For a command or shell, pass the set to [the terminal bridge](terminal.flex)
as the last argument to `ssh_terminal(s,command,term,t)`. The caller
remains responsible for cleanup. For a custom event loop, use this order.

1. Call `ssh_tunnels_step(t)` once per turn. It returns 1 on success,
   including no progress, or 0 on failure. It restores the caller's
   selected channel, accepts at most one client per listener and services
   both directions on every relay. It never directly reads or pumps the
   SSH descriptor or waits on local sockets. SSH packet sends, automatic
   rekey and transport-level read-ahead retain the shared transport's
   synchronous I/O and timeout behavior.
2. Service keepalives with `ssh_keepalive_tick(s)`. Call
   `ssh_tunnels_pollfds(t,p)` with room for 40 Linux poll descriptors
   (320 bytes) after your own descriptors. Add its return value to the poll
   count. Include the SSH descriptor separately. No copy of `revents`
   back to the library is required.
3. Use `ssh_tunnels_wait(t,ms)` to shorten your timeout for setup
   deadlines and buffered work. Use -1 for no caller deadline. If the poll
   descriptors were omitted, a 10 ms fallback covers local readiness.
   Apply `ssh_keepalive_wait` too when using keepalives.
4. Poll the combined descriptor list. Call `ssh_channel_pump(s)` for a
   queued packet or readable SSH descriptor. Repeat the step after every
   wakeup, including timeouts.

Each relay adds two 32 KiB buffers to the channel's bounded receive ring.
Short writes retain the unsent suffix. Uploads stop reading when their
slot is full and honor SSH send credit. A local FIN becomes an SSH EOF
after queued uploads drain. An SSH EOF becomes `shutdown(SHUT_WR)` after
the last downloaded byte reaches the socket. Either side can continue
sending after receiving EOF. SSH CLOSE stops new uploads.

## Verification

The [native tests](tests/tunnels.flex) cover malformed and fragmented
SOCKS prefixes, IPv6 encoding, failed-address fallback, poll capacity,
setup expiry, zero send credit and the caller's channel selection. The [OpenSSH
tests](../../tests/ssh/tunnels.py) use disposable loopback listeners and
keys for both native compiler pipelines. They exercise 24 live forwards,
slow readers, both FIN orders, refused forwarding, rekey, TCP resets,
signal shutdown, port reclamation and subsequent session use.

The [source contracts](proofs/tunnels.flex) check authenticated-client
eligibility, rule selection, frame and buffer bounds, reply staging,
poll interests, timeouts, half-close gating and signal masks. They do
not establish whole-protocol correctness, kernel behavior or liveness.
Run from the checkout root with a current compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
"$compiler" verify libs/ssh/proofs/tunnels.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
python3 -B tests/ssh/tunnels.py "$compiler"
```
