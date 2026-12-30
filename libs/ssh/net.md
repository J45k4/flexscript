# Native TCP and name lookup

Import `"ssh/net.flex"` for the TCP layer alone. [The implementation](net.flex)
uses the native socket runtime and the shared [byte helpers](../crypto/common.flex).
Compile directly on Linux x86-64 or [Windows x64](../../docs/windows.md).
On Windows the TCP layer uses Winsock and the system resolver.
For Linux ARM64 use the
[SSH cross-builder](arm64.md) so the networking, crypto and application
modules all use the target ABI. The executable needs no libc, dynamic loader
or external resolver process.
The [address and DNS codecs](dns.flex) perform no I/O.

## Socket ownership

| Call | Result |
| --- | --- |
| `ssh_tcp_connect(host,port,timeout_ms)` | Connected socket or −1. Supply a NUL-terminated host and an integer port from 1 through 65535. |
| `ssh_tcp_listen(port,backlog)` | IPv4 listener bound to `127.0.0.1` or −1. Port 0 asks the OS for a free port. Use a positive backlog that fits a signed 32-bit integer. |
| `ssh_tcp_accept(listener,timeout_ms)` | Accepted socket or −1. The listener must already be nonblocking and remains open. |
| `ssh_tcp_port(fd)` | Local IPv4 or IPv6 port from `getsockname`, or −1. |

New descriptors have `O_NONBLOCK` and `FD_CLOEXEC` from creation. A return
value of zero is a valid descriptor. Close an owned descriptor once with
`sn_close(fd)`, or transfer it to an SSH session. The session constructors
`ssh_client_fd` and `ssh_server_fd` consume it even on failure. A successful
TCP connection establishes no peer identity. Verify the SSH host key
against independent trust before sending credentials.

## Deadlines and I/O

Connection and accept timeouts are **positive relative milliseconds**.
Connection attempts share one monotonic deadline with configuration reads
and DNS. Failed attempts release their remaining time to subsequent ones.
Nonblocking connect completion checks `SO_ERROR`. A blocking local
filesystem operation or scheduler delay can still take time beyond the
requested cutoff.

The internal stream functions take an **absolute monotonic deadline**.
Use `sn_deadline(sn_now(),timeout_ms)` to check the addition for overflow.
These helpers return failure on invalid or expired deadlines for nonempty I/O.

| Call | Result |
| --- | --- |
| `sn_now()` | Monotonic milliseconds or −1. |
| `sn_wait(fd,events,deadline_ms)` | 1 for the requested poll events, hangup or pending socket error. Returns 0 on timeout, invalid descriptor or poll failure. Use 1 for input and 4 for output. |
| `sn_read(fd,out,n,deadline_ms)` | One available prefix of at most `n` bytes, 0 at EOF or for a zero-length request, −1 on timeout or error. |
| `sn_write(fd,buf,n,deadline_ms)` | 1 after the entire buffer is sent with `MSG_NOSIGNAL`, 0 on failure. A partial prefix can already have been delivered. |

Keep the caller's buffers valid throughout the call. Reads and writes retry
interruptions and wait for readiness after `EAGAIN` without restarting the
deadline. Concurrent users must coordinate access and descriptor lifetime.

## Resolution policy

1. Parse strict dotted decimal IPv4 or IPv6, including compressed groups,
   dotted IPv4 tails and optional IPv6 brackets. Scoped IPv6 addresses
   are unsupported. Malformed all-numeric dotted strings fail locally.
2. Accept ASCII hostname labels of 1–63 letters, digits or interior hyphens.
   The name may contain at most 253 bytes plus one optional trailing dot.
   Resolve `localhost` and its subdomains directly to IPv4 and IPv6 loopback.
3. On Windows, use the system resolver for other names and try up to
   16 returned IPv4 or IPv6 addresses. A timeout releases the caller
   immediately. The resolver worker can finish in the background.
4. On Linux, match aliases in `/etc/hosts` case-insensitively. A match takes precedence
   over DNS, including when every matching address refuses the connection.
5. On Linux, read up to three distinct numeric nameservers from `/etc/resolv.conf`.
   Try A first, then AAAA if needed. Reserve half the remaining time for
   the initial family and share each family's budget across alternatives.
   Each DNS server attempt has a 1500 ms ceiling, including any TCP retry.

The following details apply to the Linux resolver and to explicitly supplied
configuration files on either platform.
Configuration files are limited to 64 KiB each. An oversized file or a
read error fails the lookup. A missing hosts file counts as empty. There
is no search list expansion, NSS, mDNS, IDNA conversion or DNS cache.
Use an explicit ASCII name, including any required domain suffix.

The resolver uses connected ephemeral UDP sockets to port 53 and a fresh
transaction ID from nonblocking `getrandom`. It checks the ID, flags,
question, type, class, name compression and record bounds. A matching
truncated UDP reply triggers a length-framed TCP retry to the same server.
Each attempt examines at most eight datagrams and each reply is limited
to 4096 bytes and 64 resource records. Names permit at most 16 backward
compression jumps to known label boundaries. Only matching IN answers,
possibly reached through up to eight unambiguous in-reply CNAME links,
can supply addresses. The resolver tries up to 16 distinct addresses per
result. It does not validate DNSSEC or follow aliases into another query.

## Reproduce the checks

From the repository root, run

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
python3 tests/ssh/net.py "$compiler"
"$compiler" verify libs/ssh/proofs/net.flex --no-trusted --defer-memory-aliases
```

The [offline driver](../../tests/ssh/net.py) builds the
[native tests](tests/net.flex) on the IR and direct pipelines. It checks
ELF dependencies with `readelf` when available, runs with an empty executable
search path, compares 1024 numeric inputs with `inet_pton`, and uses disposable
loopback peers and configuration files. Tests include every truncation of
a compressed response against a guard page, forged-source and malformed
replies, CNAME conflicts, size and depth limits, resolver and address
fallback, TCP fragmentation, timeouts,
partial writes, half-close and broken-pipe handling. IPv6 socket tests
require an available `::1` interface.

The [source contracts](proofs/net.flex) check the deadline and poll
arithmetic, transfer progress, socket address layout, decimal octets,
ASCII folding, DNS header policy, individual label and compression steps,
resource record bounds and answer-type selection. They leave the complete
parser loops, resolver and socket state machines, OS behavior and generated
machine code to separate testing and review.
