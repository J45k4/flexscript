# TLS trust stores

Import [trust.flex](trust.flex) with `import "tls/trust.flex";`. A trust
store is an immutable snapshot of certificate bytes from one source. Use
only sources you trust independently of the peer. The [chain verifier](verify.flex)
is responsible for X.509 validation and authentication.

## API and ownership

| Constructor | Source |
| --- | --- |
| `tls_trust_system()` | Trusted Windows roots or the installed Linux TLS bundle or hashed directory |
| `tls_trust_file(path)` | One explicit regular file or, on Linux, a CA directory at a NUL-terminated path |
| `tls_trust_der(der,n)` | One binary DER certificate |
| `tls_trust_pem(p,n)` | One or more PEM certificates |

Each constructor returns a new owned handle or zero. Memory inputs are
read-only spans of exactly `n` bytes, excluding any text terminator. Keep
them mapped and stable during the call. The loader owns its copy on return.
An empty source, a bad selected file or block, an allocation failure or a
limit violation rejects the whole load. Explicit sources never fall back
to system trust. The loader reads no environment variables. A caller that
honors `SSL_CERT_FILE` passes the chosen path explicitly.

```flex
fn select_trust(custom_path) {
    if custom_path {return tls_trust_file(custom_path);}
    return tls_trust_system();
}
```

* `tls_trust_count(t)` returns the number of entries. Indices start at zero.
* `tls_trust_data(t,i)` and `tls_trust_size(t,i)` return a borrowed read-only
  DER pointer and its length. Both return zero for an invalid index.
* Keep the handle alive until all users, including TLS sessions borrowing
  it, have finished. `tls_trust_free(t)` wipes and releases the store and
  returns zero. All views become invalid. Free each owned handle once.
  The accessors and free function also accept a zero handle and return zero.

There is no global cache. Load a new handle to pick up trust changes.

## Windows discovery

The [Windows runtime](../../platform/windows/trust.flex) opens the current
user's logical `ROOT` store read-only. It requests server authentication
from `CertGetCertificateChain` for each candidate and accepts only single-root
chains with no reported errors. If Windows reports `NTE_BAD_ALGID` for a
certificate, the runtime excludes that certificate and continues enumeration.
Other failures of the chain API abort the snapshot.
Enumeration uses cached data and disables
automatic root updates and issuer downloads. The snapshot can therefore
omit roots that Windows would otherwise retrieve on demand.

Flexscript still verifies the peer chain and identity. The snapshot does
not implement all Schannel policy or online revocation checks. For a private
trust source pass a PEM bundle or DER file explicitly.

## Linux discovery

The loader uses native Linux x86-64 system calls and Flexscript byte,
Base64 and DER helpers. It performs no network or foreign library calls.

The loader tries these files in order.

1. `/etc/ssl/certs/ca-certificates.crt`
2. `/etc/pki/tls/certs/ca-bundle.crt`
3. `/etc/ssl/ca-bundle.pem`
4. `/etc/pki/tls/cacert.pem`
5. `/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem`
6. `/etc/ca-certificates/extracted/tls-ca-bundle.pem`
7. `/etc/ssl/certs/ca-bundle.crt`
8. `/etc/ssl/cert.pem`

Only `ENOENT` and `ENOTDIR` advance the search. An open error such as
permission denial, a nonregular file or a rejected bundle stops discovery.
If all eight paths are absent, the loader scans `/etc/ssl/certs` for names
consisting of eight hexadecimal digits, a dot and one or more decimal
digits, such as `0123abcd.0`. It ignores CRL names such as `0123abcd.r0`.
The filename selects a candidate. The loader does not validate the name
against the certificate subject.

An explicit directory also admits nonhidden names ending in `.crt`, `.cer`,
`.der` or `.pem`, ignoring ASCII case. The scan is nonrecursive. Selected
entries must resolve to readable regular files. Symlinks are followed,
including links outside the directory, so protect both the directory and
its targets. Bundle order and duplicate entries are preserved. Directory
order follows the filesystem and aliases count separately.

## Formats and bounds

* A file beginning with byte `0x30` must hold exactly one DER certificate.
  The envelope is a definite, minimally sized SEQUENCE containing two
  nonempty SEQUENCEs and a nonempty byte-aligned signature BIT STRING.
  The loader leaves their contents to the verifier.
* PEM uses exact `-----BEGIN CERTIFICATE-----` and
  `-----END CERTIFICATE-----` lines. LF, CRLF, CR and a final line without
  a newline are supported. Blank lines, spaces and tabs are allowed, as
  are whole-line `#` comments outside blocks. The Base64 payload must use
  canonical RFC 4648 padding and tail bits. NUL, unrelated text, private
  keys and auxiliary `TRUSTED CERTIFICATE` blocks reject the source.
* Limits are 1 MiB per DER certificate, 2,048 certificates per store,
  8 MiB total input including PEM formatting, and 8,192 directory records
  including ignored names and dot entries. The store reserves the input
  size plus 32,785 bytes. Directory loads reserve the full input budget.
* At most two descriptors are open at a time, both close-on-exec.
  Files must match the initial size through an EOF probe. Size, mtime and
  ctime are checked again on the same descriptor after the read or scan.
  Each read loop and directory scan retries up to eight interrupts. Other
  I/O errors, including close errors, abort the load. These checks do not
  provide a transactional filesystem snapshot or a wall-clock deadline.

## Offline checks

From the repository root, set `FLEXSCRIPT` to a current compiler. The
[fixture driver](../../tests/https/trust.py) runs the [memory suite](tests/trust.flex)
in raw and checked mode on both native pipelines. File tests compare the
installed roots byte for byte using the Python standard library. Disposable
fixtures exercise rejection and cleanup under descriptor and address-space
limits. No CA is installed or modified.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
export FLEXSCRIPT="${FLEXSCRIPT:-flexscript}"
python3 tests/https/trust.py "$FLEXSCRIPT"
"$FLEXSCRIPT" verify libs/tls/proofs/trust.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [source contracts](proofs/trust.flex) check input and allocation
bounds, record insertion and lookup, DER field bounds, exact PEM delimiters,
line and name scanning, Base64 compaction bounds, the filename extension
allowlist, and selected file metadata, read and directory-record decisions.
DER fields use arbitrary readable spans. Their composition uses a fixed
1 MiB model buffer with a symbolic input length. The contracts do not prove
the entire parser, Linux I/O, allocation lifetimes, filesystem integrity,
certificate validation or the native compiler.
