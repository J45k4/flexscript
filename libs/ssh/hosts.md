# Checking SSH host keys

Import `"ssh/hosts.flex"` for the native Linux x86-64 readers. The caller
supplies the trust data and the exact host used for the connection. These
functions never create a file, learn a key on first use, look up a home
directory, or invoke an external tool.

| Call | When it returns 1 |
| --- | --- |
| `ssh_known_hosts(path,host,port,pub)` | The named OpenSSH file trusts this host and raw 32-byte Ed25519 public key. |
| `ssh_known_hosts_check(data,n,host,port,pub)` | The same check succeeds on exactly `n` bytes in memory. Exclude any terminating NUL. |
| `ssh_public_key(path,pub_out)` | A single plain `ssh-ed25519` public key was loaded into the caller's 32 writable bytes. |

All three return 0 on failure. **Stop authentication on a failed check.**
The public-key loader leaves its destination unchanged on failure. Use a
trusted, independently provisioned file for a server pin or a single
authorized client key. The SSH transport must also verify the peer's
signature. For a live client, [`ssh_verify_host`](transport.flex) applies
the file check to the key from the signed handshake.

Supply NUL-terminated paths and host strings. Keep all input buffers valid
and stable during the call. Native pointer checks cannot verify mappings.
The file APIs require regular files and follow ordinary Linux path
resolution, including symlinks. The caller controls file ownership,
permissions and updates. Reads must reach EOF at the reported size. The
reader checks size, modification time and change time on the same descriptor
again after reading.

## Matching rules

* Pass the unbracketed host and a port from 1 through 65535. Port 22 looks
  up `example.test`. Port 2222 looks up `[example.test]:2222`. IPv6 works
  the same way, for example `[2001:db8::1]:2222`. The lookup name folds
  ASCII letters to lowercase. There is no DNS lookup, alternate address
  check, trailing-dot removal, IDNA conversion or IPv6 reformatting.
* The host is 1–255 bytes of ASCII letters, digits, dot, hyphen, underscore,
  colon or percent. This is a lookup identity, so the caller is responsible
  for supplying the intended DNS name, address or alias.
* Plain patterns match the complete lookup name. `*` matches zero or more
  bytes and `?` matches one. Brackets are literal. A comma list needs a
  positive match and no matching `!` exclusion. For example,
  `*.example.test,!staging.example.test` excludes staging from that line.
  An individual pattern has at most 1023 bytes after the optional `!`.
* A hashed host field must stand alone. OpenSSH `|1|salt|digest` uses
  canonical padded Base64 for the 20-byte salt and 20-byte digest. The
  private HMAC-SHA1 implementation is used only for hostname lookup.
* Any ordinary matching key can authorize a host. A matching `@revoked`
  record for that key overrides every positive match, in either order.
  Other keys can coexist. `@cert-authority` never authorizes a raw key.
  Certificate verification and host-key algorithms other than Ed25519
  are outside this API.

## Input limits and rejection

Known-hosts input is limited to 1 MiB, a public-key file to 64 KiB, and
each line to 16 KiB excluding its terminator. LF, CRLF and an unterminated
final line are accepted. Spaces and tabs separate fields. Blank lines,
lines beginning with `#` after indentation and comments following the key
are ignored. Embedded NUL, bare CR, DEL and other ASCII controls except
tab and line endings reject the input, including in comments.

Parsing fails closed across the file. A malformed record, unsupported
marker, malformed hash or oversized line can reject a lookup even after a
good match. The binary key's algorithm must agree with the text field
(at most 64 bytes). Other algorithms are skipped after Base64 and wire-name
checks. Their algorithm-specific bodies are opaque. An Ed25519 blob must
be exactly the two SSH strings `ssh-ed25519` and 32 key bytes. Accepted
keys pass [strict point validation](../crypto/curve25519.flex). The
single-key loader rejects options, markers and additional key lines.
It does not interpret `authorized_keys` restrictions.

## Reproduce the checks

From the repository root, with a current compiler and OpenSSH's
`ssh-keygen` installed for the optional file comparisons, run

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
python3 tests/ssh/hosts.py "$compiler"
"$compiler" verify libs/ssh/proofs/hosts.flex --no-trusted --defer-memory-aliases
```

The [offline driver](../../tests/ssh/hosts.py) runs the
[native tests](tests/hosts.flex) on the IR and direct pipelines, then uses
disposable OpenSSH keys, `ssh-keygen -H`, Python HMAC and pattern fixtures.
The binaries run with an empty executable search path. The native tests
also run without arguments or fixtures. They put inaccessible pages directly
after input buffers and compare 84,568 short wildcard cases with a recursive
reference.

The [source contracts](proofs/hosts.flex) cover line and field scanner
bounds and termination, ASCII matching, exclusion and revocation decisions,
the wire header, the 32-byte comparison and output copy, hash framing,
selected SHA-1 steps, file metadata checks and read progress.
They leave the complete parser, wildcard algorithm, HMAC
composition, filesystem behavior and emitted machine code to separate
testing and review.
