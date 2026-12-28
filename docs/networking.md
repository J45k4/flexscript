# TCP, HTTP and HTTPS

## Native TLS and HTTPS clients

On Linux x86-64, [`import "tls";`](../libs/tls/README.md) connects to TLS
1.2 and 1.3 servers. [`import "https";`](../libs/https/README.md) performs
verified requests with HTTP/1.1 or [HTTP/2](../libs/http2/README.md).
The programs use Flexscript for DNS, cryptography, certificate validation
and HTTP. They run without a dynamic loader, libc, OpenSSL or a helper
program. They need a reliable clock and trusted CA certificates, supplied
by the application or found in the [Linux trust store](../libs/tls/trust.md).

Use a current native compiler built from this tree. If your installed
`flexscript` is an older bootstrap binary, set `FLEXSCRIPT` to the path
of the freshly built compiler. Build the [TLS connection example](../examples/tls-connect.flex),
[HTTPS GET example](../examples/https-get.flex) and
[command-line client](../tools/flexhttps.flex) from the checkout.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
mkdir -p build
"$compiler" examples/tls-connect.flex -o build/tls-connect
"$compiler" examples/https-get.flex -o build/https-get
"$compiler" tools/flexhttps.flex -o build/flexhttps
build/tls-connect example.com 443
build/https-get https://example.com/
build/flexhttps --verbose --head https://example.com/
```

These clients are experimental. Read the [supported certificate profile](../libs/tls/verify.md)
and [proof scope and test commands](../libs/https/proofs/README.md).
The [incremental HTTP/1.1 API](../libs/http/README.md) and the compiler's
download path retain their existing system integrations.

## Native HTTPS server

[`import "https/server.flex";`](../libs/https/server.md) serves HTTP/1.1
and multiplexed HTTP/2 on Linux x86-64. The listener polls up to 64 peers
on one thread. It uses native [TLS 1.2 and 1.3](../libs/tls/server.md)
and supports SNI certificate selection and ALPN. A configuration can
require client certificates or enable session resumption. Both features
are off by default and cannot be enabled together.

Build the [example](../examples/https-server.flex) with a current compiler
and supply a leaf-first certificate chain and its matching unencrypted
[private key](../libs/tls/identity.md). By default it binds IPv4 loopback.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build
"${FLEXSCRIPT:-flexscript}" examples/https-server.flex -o build/https-server-example
build/https-server-example chain.pem key.pem --port 8443
```

In another terminal, try `build/flexhttps --ca ca.pem https://localhost:8443/`
with the issuing CA and a certificate valid for localhost. The
[server guide](../libs/https/server.md) covers application integration,
deadlines and memory bounds. Review the [verification scope](../libs/https/proofs/README.md)
before using this experimental implementation with sensitive traffic.

## TCP and SSH

The [native SSH-2 library](../libs/ssh/README.md) and [flexssh client](../libs/ssh/cli.md)
use a separate [TCP and DNS implementation](../libs/ssh/net.md) and
[native cryptography](../libs/crypto/README.md). These run without FFI on
Linux x86-64 and ARM64. See [key exchange](../libs/ssh/hybrid.md) for
ML-KEM-768 with X25519, [host verification](../libs/ssh/hosts.md) for
OpenSSH CA and revocation policy, and [routing](../libs/ssh/channels.md#jump-hosts)
for multi-hop connections. [Git SSH remotes](../libs/git/ssh.md) use the
same transport, with a separate host check at each hop.

The `lib/net.flex` adapter uses raw Linux system calls for TCP and the
system's `getaddrinfo` through the general FFI interface.

```flex
import "lib/net.flex";

fn main() {
    let socket = tcp_connect("example.com", "80", 5000);
    if socket < 0 { return 1; }
    let request = "GET / HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n";
    let deadline = net_now() + 5000;
    if !tcp_write(socket, request, net_length(request), deadline) {
        tcp_close(socket); return 1;
    }
    let buffer = alloc(4096);
    let count = tcp_read(socket, buffer, 4096, deadline);
    if count > 0 { syscall(1, 1, buffer, count, 0, 0, 0); }
    tcp_close(socket);
    return count < 0;
}
```

Import paths are relative to the source file: adjust the example's path to where
it is saved. `net_now()` returns monotonic milliseconds. Connect takes a relative
timeout; read/write/accept take an absolute deadline. The system resolver can
block independently of that timeout. The updater isolates downloads in a worker
process and applies a separate deadline to the entire operation.

| Function | Result |
| --- | --- |
| `tcp_connect(host, service, timeout_ms)` | Connected nonblocking socket or -1. |
| `tcp_listen(host, service, backlog)` | Nonblocking listener or -1; host may be zero for any address. |
| `tcp_accept(listener, deadline)` | Connected nonblocking socket or -1. |
| `tcp_read(socket, buffer, capacity, deadline)` | Byte count, zero at EOF, or -1. |
| `tcp_write(socket, buffer, size, deadline)` | 1 after all bytes are sent, or 0. |
| `tcp_close(socket)` | Raw close syscall result. |

Resolution tries available IPv4 and IPv6 addresses. Reads may be partial; writes
handle partial sends, interruption and backpressure. `net_message` contains a
static error string after a failure.

## OpenSSL adapter

Import `lib/tls.flex`. `tls_connect(host, service, timeout_ms)` returns a session
or zero. `tls_read(session, buffer, capacity)` returns a byte count, zero after a
clean TLS shutdown, or -1. `tls_write(session, buffer, size)` returns 1 or 0.
`tls_close(session)` frees the OpenSSL session/context and closes the socket.
The session's deadline applies throughout the connection.

TLS requires OpenSSL 3 (`libssl.so.3`) and trusted CA certificates. It verifies
the server's certificate chain and hostname, sends SNI, and requires TLS 1.2 or
newer. The default OpenSSL trust store is used, including OpenSSL's
`SSL_CERT_FILE` and `SSL_CERT_DIR` configuration. There is no insecure mode.

## Compiler HTTP and HTTPS downloads

Import `lib/http.flex`. `https_get(url, max_bytes, timeout_ms)` returns 1 or 0.
`http_get(url, max_bytes, timeout_ms)` accepts both HTTP and HTTPS. Plain HTTP
uses Flexscript TCP sockets without loading OpenSSL. HTTPS verifies certificates
and hostnames through OpenSSL; `https_get` continues to require HTTPS throughout.
On success, `http_output` points to the downloaded bytes and `http_size` is the
length. Data can contain zero bytes; use the length rather than string operations.

The client handles HTTP/1.0 and HTTP/1.1, Content-Length, chunked framing with
trailers, and clean close-delimited bodies. It follows up to five redirects,
including root-relative redirects. `http_get` can follow HTTP-to-HTTPS redirects;
both entry points reject HTTPS-to-HTTP redirects. Metadata and
headers are bounded; truncated, ambiguous and oversized responses are rejected.
Scratch storage is reclaimed after each request. The returned body stays valid
until the next `http_get`/`https_get` or an explicit `https_free()` call. The final
URL is available in `http_url` for relative source resolution. The maximum body
limit is 64 MiB. This first client uses direct connections,
DNS names or IPv4 URL hosts, and identity content encoding. IPv6 URL literals,
proxy configuration, HTTP/2, compression, interim responses and arbitrary relative
redirects are not implemented.

The compiler downloader tests run from a full source checkout. Build
`build/tools` once using the instructions in `docs/bootstrapping.md`.

```sh
build/tools/test-network build/flex
```

The test suite uses local TCP and TLS servers and checks certificate/hostname
rejection, framing, redirects, timeouts, fragmented responses and server sockets.
