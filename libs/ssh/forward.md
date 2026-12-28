# Forward one local TCP connection

On Linux x86-64 or [ARM64](arm64.md), import `"ssh/forward.flex"`. The
[forwarder](forward.flex) accepts one IPv4 loopback client and opens one
RFC 4254 `direct-tcpip` channel on an authenticated SSH client connection.
The SSH server connects to the configured destination. In this example,
the service listens on port 8080 on the **SSH server's** loopback interface.

```flex
import "ssh/forward.flex";

fn serve_once(s) {
    let listener=ssh_tcp_listen(18080,1);
    if listener<0 {return 0;}
    let ok=ssh_forward_once(s,listener,"127.0.0.1",8080,30000);
    syscall(3,listener,0,0,0,0,0);
    return ok;
}
```

## Contract

`ssh_forward_once(s,listener,target_host,target_port,timeout_ms)` returns
1 after a successful relay and channel close, or 0 on failure. Supply an
authenticated client session with no active channel. Keep the session,
listener and destination stable and exclusively owned during the call.

* Use `ssh_tcp_listen(port,backlog)` to listen on `127.0.0.1`. Port 0
  chooses a free port, available from `ssh_tcp_port(listener)`. An imported
  listener must be nonblocking TCP bound to an IPv4 address in `127.0.0.0/8`.
  The forwarder also checks both endpoints of the accepted socket and
  reports the client's actual address and source port in the SSH request.
* Select a trusted, explicit destination. Pass a NUL-terminated host of
  1–255 printable ASCII bytes without spaces and a port in 1–65535.
  The SSH server resolves the host and enforces its forwarding policy.
  A local client cannot choose a different target through the byte stream.
  For SOCKS5, multiple clients or remote listeners, use [persistent forwarding](tunnels.md).
* **Any local process able to connect to the listener can use the service.**
  Loopback binding does not authenticate local users. Limit the lifetime
  of the listener and restrict permitted destinations on the SSH server.
* The caller retains the listener and SSH connection on every return.
  The forwarder closes the accepted socket and cleans up its own channel.
  It does not retry failed transfers. A failure can follow partial delivery.
  After a transport error, close the failed session with `ssh_close(s)`.

Use 1–2147483647 milliseconds for `timeout_ms`. This limits the accept wait
and, separately, inactivity during the relay. Moving bytes or propagating a
half-close restarts the idle timer. SSH control traffic alone does not.
SSH channel open, packet I/O, rekey and close use the connection's own
timeouts, so the call can take longer than `timeout_ms`.

## Data flow and checks

Each direction has a 32 KiB buffer in addition to the SSH channel's bounded
receive window. Upload packets respect current send credit. A short local
write preserves the unsent suffix while uploads continue. A local FIN
triggers SSH EOF after queued uploads drain. SSH EOF triggers local
`shutdown(SHUT_WR)` after all received bytes are written. Either side can
keep sending after the other side has finished. SSH CLOSE ends both
directions and an unsent upload fails the relay.

The [native tests](tests/forward.flex) use only ephemeral IPv4 loopback
connections. A disposable authenticated SSH peer checks the destination
and originator, refuses a channel and lets a second one time out. The
same listener and session then handle both half-close orders with small
send windows. One client delays reading a 96 KiB binary download until
its upload finishes. The peer replies directly without dialing another
service.

The [source contracts](proofs/forward.flex) check session
eligibility, socket address decoding, origin formatting bounds, buffer
updates, packet sizing and poll interests. They do not prove kernel
behavior, end-to-end liveness or the full SSH protocol.

Run from the checkout root with a current compiler and permission to use
IPv4 loopback sockets.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
mkdir -p build/ssh
for pipeline in ir direct; do
    "$compiler" --native-pipeline "$pipeline" libs/ssh/tests/forward.flex \
        -o "build/ssh/forward-$pipeline" || exit 1
    PATH='' "build/ssh/forward-$pipeline" || exit 1
done
"$compiler" verify libs/ssh/proofs/forward.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```
