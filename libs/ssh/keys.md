# Loading an OpenSSH Ed25519 private key

Import `"ssh/keys.flex"` on Linux x86-64 or [ARM64](arm64.md). The [loader](keys.flex)
uses Flexscript and Linux system calls. It does not search for identities,
prompt for a password, invoke OpenSSH, or load a shared crypto library.

For SSH login with Ed25519, ECDSA P-256 or RSA SHA-2, see
[OpenSSH user identities](identity.md). Those calls share the file and
encryption policy below. The seed-returning calls here accept Ed25519 only.

| Call | Input |
| --- | --- |
| `ssh_key_parse(input,n,pass,pass_n,seed_out)` | Exactly `n` bytes of an OpenSSH armored private key, excluding any C string terminator |
| `ssh_key_load(path,pass,pass_n,seed_out)` | An explicit, nonempty, NUL-terminated file name of at most 4095 bytes before the terminator |

Both calls return **1 and write the raw 32-byte Ed25519 seed** on success.
A zero result leaves the destination unchanged. Always check the result,
including when reusing storage that already contains a key.

Supply readable, stable inputs and a separate writable 32-byte destination.
The loader checks lengths, pointer arithmetic and output overlap. A native
pointer must refer to mapped storage. The passphrase consists of exactly
`pass_n` bytes, up to 1 MiB. No encoding conversion or trimming occurs.
Use `0,0` for no passphrase. A plain key ignores a supplied passphrase.
An encrypted key requires a nonempty one.

This example obtains the public key and wipes the temporary seed on both
success and failure. The caller still owns the passphrase and any input
key text and should wipe those buffers after use.

```flex
import "ssh/keys.flex";

fn read_public(path,pass,pass_n,pub_out) {
    let seed=alloc(32);
    if seed<=0 {return 0;}
    let ok=ssh_key_load(path,pass,pass_n,seed)
        && crypto_ed25519_public(seed,pub_out);
    crypto_wipe(seed,32);
    syscall(11,seed,32,0,0,0,0);
    return ok;
}
```

## File policy

`ssh_key_load` requires a regular file owned by the effective user with a
single hard link and mode **0400 or 0600**. It refuses a symlink in the
final path component. It opens the file with close-on-exec and nonblocking
flags, checks the opened descriptor before and after the read, requires
EOF at the declared size and rejects changes in size, modification time
or inode change time. The checks apply even to a privileged caller.

Choose a trusted directory and path. These checks do not authenticate
parent directories or prevent concurrent writers. In-memory parsing has
no filesystem policy. Both APIs limit the armored input to 65536 bytes.

## Accepted format

* Supply exactly one `BEGIN OPENSSH PRIVATE KEY` block with its matching
  end marker and final newline. Use consistent LF or CRLF line endings
  and nonempty Base64 lines of uniform width apart from a possibly
  shorter final line. The [Base64 decoder](../crypto/base64.flex) requires
  canonical padding and unused bits.
* The binary format is `openssh-key-v1` with its terminating NUL, one
  plain `ssh-ed25519` public blob and one private section. Plain keys use
  cipher and KDF `none`, empty options and 8-byte alignment.
* Encrypted keys use `aes256-ctr` and `bcrypt`, a 16-byte salt, **1 through
  256 rounds** and 16-byte alignment. The [bcrypt_pbkdf](bcrypt.flex)
  implementation derives a 32-byte key and 16-byte IV from two interleaved
  output blocks. Costs outside the limit fail before derivation.
* The loader checks both checkints, the complete inner public blob, the
  64-byte seed-plus-public field, the NUL-free comment and the exact
  ascending padding bytes. An aligned record has zero padding bytes.
  [Ed25519](../crypto/curve25519.flex) must reproduce the public key from
  the seed before the loader releases it. Trailing bytes are rejected.

**AES-CTR provides no authentication.** The consistency checks detect a
wrong passphrase and many corruptions. They cannot establish who supplied
a key or detect every change to an unauthenticated comment. Pin the
expected public key independently when identity matters. Blowfish uses
secret-indexed tables. The loader makes no constant-time guarantee. It
wipes its own scratch storage before release, with the same limitations
on registers, compiler temporaries, swap and dumps as [native crypto](../crypto/README.md).

## Reproduce the checks

Run from the checkout root. The [native tests](tests/keys.flex) use the
published RFC 8032 test seed, an independently encrypted fixture, Blowfish
and NIST AES-CTR vectors, field mutations and inaccessible guard pages.
The optional [interop test](../../tests/ssh/keys.py) uses Python's standard
library and local `ssh-keygen` in a temporary directory. It compares only
derived public keys and exercises file permissions and all AES padding
lengths. Neither suite needs a network connection or user credentials.

```sh
set -e
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for pipeline in ir direct; do
    "$compiler" --native-pipeline "$pipeline" libs/ssh/tests/keys.flex -o "$tmp/keys"
    env -i "$tmp/keys"
done
"$compiler" verify libs/ssh/proofs/keys.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
python3 tests/ssh/keys.py "$compiler"
```

The [source contracts](proofs/keys.flex) check early length rejections in
both public APIs, the profile and public header readers, cost, output
separation, duplicated fields and checkints, padding, file metadata policy,
read progress, counter carry, Blowfish F, bcrypt byte placement and the
final conditional seed copy. Some memory contracts use fixed disjoint
model addresses with arbitrary contents.
These checks leave open the complete decoder, KDF, curve and cipher
composition, filesystem behavior, machine code and physical erasure.
