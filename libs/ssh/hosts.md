# Checking SSH host keys

Use the [read-only checks](#read-only-checks) for independently provisioned
keys. For a human decision on the first connection, use
[interactive verification](#interactive-verification). Both paths require
a valid signature from the server before login.

## Read-only checks

Import `"ssh/hosts.flex"` on Linux x86-64 or [ARM64](arm64.md). The caller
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

## Interactive verification

Import [`ssh/enroll.flex`](enroll.flex). Call the verifier once after
`ssh_connect` or `ssh_client_fd`, before attempting authentication.
For example, this function returns a verified client ready for login or 0.

```flex
import "ssh/enroll.flex";

fn connect_verified(host,port,path) {
    let s=ssh_connect(host,port,15000);
    if !s {return 0;}
    if !ssh_verify_host_interactive(s,path,1,30000) {return ssh_close(s);}
    return s;
}
```

`ssh_verify_host_interactive(s,path,ask,timeout_ms)` returns 1 for a
trusted key. A failed decision returns 0, disables login and sets a
diagnostic in `ssh_error(s)`. Inspect it before calling `ssh_close(s)`.
A server, failed session or session without a pending trust decision
returns 0 without reopening the decision. Pass 0 for `ask` to forbid
prompts and writes. Pass 1 to allow a prompt **only for an unknown host**.
Other values fail. The stricter file rules below apply in both modes.
`ssh_verify_host` retains its existing read-only behavior.

| State after the full lookup | Result |
| --- | --- |
| An ordinary exact key matches and no matching revocation applies | Proceed without a prompt or write. |
| No record covers this name and port | Ask only when explicitly enabled. A missing file, empty file or file containing only unrelated records can reach this state. |
| The name matches different keys or only a CA, another algorithm or revocation policy | Reject the conflict. |
| The presented key is revoked for this name | Reject even if another line trusts it. |
| Invalid input, unsafe storage or an I/O failure | Reject. |

This decision uses the [same matching rules](#matching-rules) for hashed
names, wildcard lists and exclusions. Resolve changes and revocations
independently with the server administrator. There is no override prompt.

### Checking the fingerprint

The verifier checks the retained Ed25519 signature over the initial
exchange hash again before using the server key. The prompt shows the
canonical host identity and the OpenSSH `SHA256:` fingerprint. Compare it
through an independent trusted channel, for example by asking the
administrator to run the following at the server console.

```sh
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256
```

**Accepting an unchecked fingerprint can pin an impersonator's key.**
The signature proves possession of a key. The independent comparison
identifies its owner.

Only a foreground controlling terminal at `/dev/tty` can answer. The
prompt disables echo and flushes pending input. Type exactly `yes` and
press Enter (CR or LF). Short forms, spaces, editing keys, cancellation,
EOF and timeouts reject the key. Redirected stdin cannot supply consent.
Terminal settings are restored on ordinary return paths. Serialize use
of the terminal and session. A forced process termination can prevent
cleanup.

`ssh_host_fingerprint(s,out,capacity)` lets a caller inspect a live
signed client, including after login. Give it at least 51 writable bytes
separate from the session. It returns 50 and writes a NUL-terminated
string, or returns −1 without changing the output. It hashes the 51-byte
SSH key blob (both length-prefixed fields) with SHA-256 and encodes the
digest as 43 unpadded Base64 characters after `SHA256:`. Reading this
string never authorizes login.

### Storage and concurrency

* Supply a stable path of 1–4095 bytes with components up to 255 bytes.
  The parent directory must already exist. The verifier walks directories
  from `/` or the current directory, rejecting symlinks, `..` and unsafe
  ownership or permissions. Directories must belong to the effective user
  or root and forbid group and other writes. A root-owned sticky directory
  such as `/tmp` is permitted only as an ancestor of a protected directory.
* Existing files must be regular, single-linked, owned by the effective
  user or root, with permissions limited to a subset of 0644. To add a key,
  the effective user must own and have write permission on the directory
  and any existing file. An update creates a new inode with mode 0600.
  The new record stores the canonical host name in **plain text**, even
  alongside hashed entries. It preserves prior bytes and adds a missing
  final newline if necessary. The result must fit the 1 MiB limit.
* [File operations](enroll-file.flex) use advisory locks on the directory
  and any existing file. They release locks before asking, then reacquire
  exclusive locks and reread the current file. A concurrent exact enrollment
  succeeds without a duplicate. Conflicts, revocations, a disappeared
  file or a different parent directory abort the update.
* The writer stages the complete contents in the same directory, checks
  the file and permissions, calls `fsync` and publishes by atomic rename.
  A new name uses `RENAME_NOREPLACE`. The directory is synced and the
  published inode checked before login. A failure after rename can leave a
  complete record installed. A crash can also leave a private staging file.
  Replacement changes inode metadata and does not preserve custom ACLs or
  extended attributes. Use a trusted local filesystem supporting these
  operations. Uncooperative writers with the same privileges can race
  advisory locks.
* Use 1–2147483647 milliseconds. The file lookup, lock waits, prompt and
  recheck share a monotonic deadline. Filesystem calls, CPU work and
  scheduling can delay return.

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
`ssh-keygen` installed for the file comparisons, run the following.
The enrollment driver also needs `sshd`, an unprivileged user, loopback
and private pseudo-terminals.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
python3 tests/ssh/hosts.py "$compiler"
python3 tests/ssh/enroll.py "$compiler"
for proof in hosts enroll; do
    "$compiler" verify "libs/ssh/proofs/$proof.flex" --no-trusted --defer-memory-aliases \
        --circuit-gates=524287 --circuit-words=131072
done
```

The [offline driver](../../tests/ssh/hosts.py) runs the
[native tests](tests/hosts.flex) on the IR and direct pipelines, then uses
disposable OpenSSH keys, `ssh-keygen -H`, Python HMAC and pattern fixtures.
The binaries run with an empty executable search path. The native tests
also run without arguments or fixtures. They put inaccessible pages directly
after input buffers and compare 84,568 short wildcard cases with a recursive
reference.

The [enrollment driver](../../tests/ssh/enroll.py) exercises the
[native verifier](tests/enroll.flex) on both pipelines with an independent,
disposable OpenSSH peer. It checks the fingerprint against Python and
`ssh-keygen`, corrupts a handshake signature, verifies terminal restoration,
rejects dangerous files and simulates concurrent writers and partial writes.

The [source contracts](proofs/hosts.flex) cover line and field scanner
bounds and termination, ASCII matching, exclusion and revocation decisions,
the wire header, the 32-byte comparison and output copy, hash framing,
selected SHA-1 steps, file metadata checks and read progress.
[Enrollment contracts](proofs/enroll.flex) check the client phase guard,
key blob, fingerprint framing, prompt eligibility and exact confirmation,
growth limits, file and directory policy, and inode metadata comparisons.
They leave the complete parser, wildcard algorithm, cryptographic operations,
terminal and filesystem behavior, concurrency and emitted machine code to
separate testing and review.
