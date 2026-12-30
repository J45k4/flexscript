# HTTPS in Flexscript

To serve HTTPS, see the [native server guide](server.md) and
[runnable example](../../examples/https-server.flex). Use
`import "https/server.flex";` for the concurrent listener.

## Client

`import "https";` provides synchronous requests and persistent HTTP/2
sessions. The [TLS client](../tls/README.md) authenticates every server
against a trusted CA and the requested hostname or IP address. Flexscript
handles TLS, HTTP/1.x and [HTTP/2](../http2/README.md) on Linux and
[Windows x64](../../docs/windows.md#networking). Linux builds are standalone.
Windows builds use system libraries for sockets, DNS, entropy and trusted roots.
Both require trusted certificate data and a working clock.

## First request

```flex
import "https";

fn main() {
    let r=https_get_url("https://example.com/");
    if !r {return 1;}
    let status=https_status(r);
    let bytes=https_data(r);
    let n=https_size(r);
    // Use the n binary bytes at bytes before releasing r.
    https_response_free(r);
    return status!=200;
}
```

The [complete GET example](../../examples/https-get.flex) writes the
body to stdout. To build it or the [CLI](../../tools/flexhttps.flex) in
a checkout, set `FLEXSCRIPT` to a current native compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
mkdir -p build
"$compiler" examples/https-get.flex -o build/https-get
"$compiler" tools/flexhttps.flex -o build/flexhttps
build/https-get https://example.com/
build/flexhttps --verbose https://example.com/
build/flexhttps --head --http2 --tls13 https://example.com/
```

`flexhttps` sends GET by default. `--head` prints the status and response
fields. `--post` reads a binary body from stdin, up to 64 MiB. Add request
fields with repeated `--header 'Name: value'` options. `--verbose` sends
the TLS version, cipher code, HTTP version and status to stderr. The client
finishes decoding the response before writing the body to stdout.

Use `--ca PATH` for a private trust source, `--http1` or `--http2` for one
protocol, `--tls12` or `--tls13` for one TLS version, and `--timeout-ms N`,
`--max-bytes N` and `--redirects N` to set limits. GET and HEAD follow up
to five redirects by default in the CLI. POST follows none. Exit status
is 0 for 2xx, 22 for another completed HTTP status, 1 for a failed
request or I/O error, and 2 for invalid command syntax.

## Requests and responses

`https_get_url(url)` calls `https_request("GET",url,0,0,0,0)`. The general
form is `https_request(method,url,headers,body,n,options)`.

* Pass NUL-terminated strings for the method, URL and optional headers.
  The method is a case-sensitive HTTP token up to 32 bytes. CONNECT and
  upgrades are unsupported. Supply an absolute ASCII `https://` URL up
  to 16,384 bytes. Use brackets around IPv6 in the URL. The fragment
  is stripped. User information in the authority is rejected.
* Pass zero for no headers or separate fields with CRLF. A final CRLF
  is optional. At most 255 fields and 65,536 bytes are accepted before
  HTTP/2 field accounting. The library owns Host, connection controls,
  Content-Length, transfer framing and `Accept-Encoding: identity`.
* `body,n` specifies a binary upload up to 64 MiB. A nonzero pointer
  with zero length requests an explicit empty body. Keep all inputs
  readable and stable until the call returns.
* A completed HTTP status, including 404 or 500, returns an **owned**
  response. Zero means the exchange failed. When options are supplied,
  `https_error(o)` gives a static message for the failed request. A new
  request clears the previous request error.
* `https_response_free(r)` releases all response storage and returns
  zero. It accepts a zero handle. Responses survive later requests
  and destruction of the options or trust store. Each response owns
  its returned strings and data until released.

| Accessor | Result |
| --- | --- |
| `https_status(r)` | Final HTTP status code |
| `https_data(r)`, `https_size(r)` | Read-only body pointer and exact byte count. Embedded zero bytes are valid. |
| `https_url(r)`, `https_redirect_count(r)` | Final URL and number of redirects followed |
| `https_header(r,name)` | First matching final header value, comparing names case-insensitively, or zero |
| `https_header_count(r)`, `https_header_name(r,i)`, `https_header_value(r,i)` | Zero-based final header iteration, preserving duplicate ordinary fields. Invalid indices return zero. |
| `https_protocol(r)` | 1 for HTTP/1.x, 2 for HTTP/2 |
| `https_alpn(r)` | 0 for none, 1 for `http/1.1`, 2 for `h2` |
| `https_tls_version(r)`, `https_cipher(r)` | TLS version and cipher suite codes for the final connection |

## Reusable options

Pass zero for defaults, or allocate `o=https_options()`. Check for zero
before setting policy. A failed setter returns zero. Check every setter
before issuing a request. Call `https_options_free(o)` when finished.

```flex
import "https";

fn fetch_private(url,ca_path) {
    let o=https_options();
    if !o {return 0;}
    let r=0;
    if https_options_ca(o,ca_path) && https_options_limits(o,10000,1048576,0)
        && https_options_protocol(o,2) {
        r=https_request("GET",url,"Accept: application/json",0,0,o);
    }
    https_options_free(o);
    return r;
}
```

| Setter | Meaning and default |
| --- | --- |
| `https_options_limits(o,ms,limit,redirects)` | Network deadline 1–3,600,000 ms, response body limit 0–67,108,864 bytes, 0–10 redirects. Defaults are 30,000 ms, 8 MiB and **zero redirects**. |
| `https_options_protocol(o,mask)` | 1 offers HTTP/1.1, 2 requires HTTP/2, 3 offers both with HTTP/2 first (default). Absence of ALPN permits HTTP/1.1 only when offered. |
| `https_options_tls(o,low,high,suite,group)` | [TLS policy](../tls/README.md#negotiation). Defaults are `0x0303,0x0304,0,29`. |
| `https_options_ca(o,path)` | Load a PEM bundle or DER file. Linux also supports CA directories. The options own this store. |
| `https_options_trust(o,t)` | Borrow an existing immutable [trust store](../tls/trust.md). The caller keeps it live. |
| `https_options_system(o)` | Select [system CA discovery](../tls/trust.md) (default). |

An explicitly failed CA selection blocks future requests until the caller
selects a usable source. There is no verification bypass or ambient
proxy, cookie, credential or CA environment configuration.

Each one-shot request opens a fresh connection per hop. The configured
deadline covers all hops. An enabled redirect must use 301, 302, 303, 307
or 308 and a valid Location. Only GET or HEAD without credentials or an
explicit body can be followed. Custom headers restrict redirects to the
same host and effective port. An unsafe redirect, a downgrade to HTTP,
or an exhausted positive budget fails the request. With redirects disabled
a redirect is an ordinary HTTP response.

## Multiple requests on one HTTP/2 connection

```flex
import "https";

fn fetch_pair(origin) {
    let s=https_h2_open(origin,0);
    if !s {return 0;}
    let a=https_h2_request(s,"GET","/first",0,0,0);
    let b=https_h2_request(s,"GET","/second",0,0,0);
    let h=https_h2_client(s);
    let ok=a && b && https_h2_wait(s,b) && https_h2_wait(s,a);
    if ok {ok=h2_status(h,a)==200 && h2_status(h,b)==200;}
    https_h2_close(s);
    return ok;
}
```

1. `https_h2_open(origin,options)` requires negotiated `h2` and a single
   HTTPS origin with no query or path other than `/`. Keep supplied
   options and any borrowed trust store alive and unchanged through
   `https_h2_close(s)`. Zero options select an owned system store.
2. `https_h2_request(s,method,target,headers,body,n)` queues a request
   and returns a positive stream id or zero. Pass an absolute path
   including its query. Only the upload bytes are borrowed after return.
   Keep them stable through completion or cancellation. The session
   sends no automatic redirects or retries.
3. `https_h2_wait(s,id)` drives all pending streams until this one
   completes or fails. Success means a complete response of any status.
   Inspect `https_h2_failed(s)` to distinguish a connection failure
   from a stream reset. The session shares one deadline. Use
   `https_h2_timeout(s,ms)` to start a new one.
4. `https_h2_client(s)` borrows the underlying [HTTP/2 handle](../http2/client.md).
   Use `h2_status`, `h2_header`, `h2_data`, `h2_size`, `h2_trailer` and
   `h2_stream_error` with that handle and the stream id. `h2_cancel(h,id)`
   cancels a pending stream. `h2_release(h,id)` retires a completed or
   failed stream and invalidates its views. At most 16 slots are retained.
5. Serialize calls. Let the session own transport I/O and destruction.
   `https_h2_close(s)` releases the connection and any remaining streams.

## Limits and checks

HTTP/1.x accepts Content-Length, chunked framing with trailers, and
close-delimited bodies terminated by TLS `close_notify`. It limits lines
to 8 KiB, total status, header and trailer input to 64 KiB, ordinary
headers per response to 128, and interim responses to eight. See
[HTTP/2 resource bounds](../http2/client.md#resource-bounds) for flow
control and per-stream memory. The response limit is also an allocation
budget per stream. Choose it with concurrency in mind.

The high-level client requests identity encoding and rejects unsupported
content encodings. The lower-level session API exposes raw fields and
payloads. There is no decompression, proxy, HTTP/3, push or client
certificate support. This experimental client awaits independent review.
Read the [TLS limits](../tls/README.md#scope) and
[proof and interoperability guide](proofs/README.md). The existing
[asynchronous HTTP/1.1 library](../http/README.md) and compiler downloader
retain their original TLS integrations.
