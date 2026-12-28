# OpenSSH security-key identities

Import `"ssh/sk.flex"` for the native Linux SSH client or
`"ssh/sk-key.flex"` for just the [identity file codec](sk-key.flex).
An identity stores the application, public key, policy flags and an opaque
credential ID. Signing requires an authenticator that holds the credential.
Protect the handle file and provision its public key through a trusted channel.

| OpenSSH algorithm | COSE algorithm | Input to `ssh_sk_new` |
| --- | --- | --- |
| `sk-ecdsa-sha2-nistp256@openssh.com` | `-7` | 64 bytes of big-endian P-256 `x \|\| y` |
| `sk-ssh-ed25519@openssh.com` | `-8` | 32 bytes of encoded Ed25519 public key |

## Login

This example verifies the server before reading an identity or opening a
[FIDO device](../fido/device.flex). It uses a plain handle file, enables
the identity's own verification policy and returns an authenticated session
or 0. The caller must eventually call `ssh_close` on a successful result.

```flex
import "ssh/sk.flex";

fn login(host,known,user,path,device) {
    let s=ssh_connect_known(host,22,known,90000);
    if !s {return 0;}
    let key=ssh_sk_load(path,0,0);
    if !key {return ssh_close(s);}
    let dev=fido_open(device,60000);
    let ok=dev && ssh_auth_sk(s,user,key,dev,0,0,0);
    fido_close(dev);
    ssh_sk_free(key);
    if !ok {return ssh_close(s);}
    return s;
}
```

`ssh_auth_sk(s,user,key,dev,pin,pin_n,mfa)` returns 1 for final success
and 0 on failure. Use a trusted client session, a NUL-terminated username
of 1–255 bytes and a live, exclusively used authenticator handle. The
caller retains both handles. Give SSH and the device enough time for user
interaction. Device operations have their own timeouts. An expired SSH
deadline prevents login even if an assertion subsequently succeeds.

* `mfa=0` requires the signed request to complete authentication.
* `mfa=1` also permits keyboard-interactive on the controlling terminal
  after a partial success explicitly offering that method. Ordinary
  rejection never triggers a prompt. The continuation shares the original
  SSH authentication deadline.

Every assertion requires user presence (UP). A verification-required
identity or a supplied PIN also requires user verification (UV).
Use `0,0` to omit the PIN. With UV required this requests verification
on the authenticator, such as a fingerprint. Supply a PIN as 4 or more
UTF-8 characters in NFC, at most 63 bytes, without a trailing NUL.
Keep PINs and file passphrases separate and wipe caller-owned buffers.
For server-side UV enforcement, configure OpenSSH's `verify-required`
option on the authorized key or the corresponding server policy.

## Handles and output

| Call | Result |
| --- | --- |
| `ssh_sk_new(rp,alg,pub,id,id_n,uv)` | An owned copy of the validated fields or 0. Use `uv=0` or `1`. |
| `ssh_sk_load(path,pass,pass_n)` | An owned file identity or 0. Use `0,0` for no passphrase. |
| `ssh_sk_rp(key)` | A borrowed, read-only NUL-terminated application string valid until free |
| `ssh_sk_uv(key)` | 1 if the file or constructor requires UV, otherwise 0 |
| `ssh_sk_free(key)` | Wipe and release a handle. Accepts 0 and returns 0. |
| `ssh_sk_save(key,path)` | 1 after publishing a new **unencrypted** 0600 identity file, otherwise 0 |
| `ssh_sk_public(key,out,cap)` | Binary SSH public blob, at most 378 bytes |
| `ssh_sk_line(key,out,cap)` | Algorithm, space, canonical Base64 blob and LF, at most 540 bytes. No comment, options or NUL. |
| `ssh_sk_sign(key,dev,pin,pin_n,msg,n,out,cap)` | SSH signature blob, 103 bytes for Ed25519 and up to 121 for ECDSA |

The three buffer-output calls return the byte count on success and −1
with the output untouched on failure. Use at least 121 bytes for signing
to avoid a capacity failure after a touch. Supply stable, mapped inputs
and disjoint writable output. Keep handles opaque and serialize their use.
Native pointer checks only establish arithmetic bounds.

The application is a NUL-terminated UTF-8 string of 4–255 bytes beginning
with `ssh:`, including the default `ssh:` itself. ASCII spaces, controls and
DEL are rejected. The ID is 1–1024 opaque bytes and can include zeros.
Only UP, optional UV and the resident-key marker are accepted in a file.
Loaded resident markers survive a save. The constructor sets UP and the
requested UV bit. Both forms use an explicit credential ID.

## File behavior

The [software-key loader](keys.md) supplies the descriptor, armor, bcrypt,
AES-CTR and padding checks. Use an explicit trusted parent directory and
a nonempty path of at most 4095 bytes. Reads accept a single-link regular
file owned by the effective user with mode 0400 or 0600, up to 65536 bytes.
Final symlinks are refused. Encrypted reads support `aes256-ctr` with
`bcrypt`, a 16-byte salt, 1–256 rounds and a nonempty passphrase of up to
1 MiB. A plain file ignores the passphrase.

The parser checks one complete `openssh-key-v1` record, both checkints,
byte-for-byte agreement of the public and inner keys including their
application, the public point, flags, ID length, empty reserved field,
NUL-free comment and exact ascending padding. AES-CTR is unauthenticated.
These checks cannot establish the origin of a file or detect all changes
to its handle or flags. The [assertion verifier](../fido/assertion.flex)
checks the selected key, application and challenge on every signature.

Saving uses fresh random checkints and an empty comment. It opens an
unnamed inode under the selected directory with `O_TMPFILE`, sets mode
0600, and writes and syncs the complete file. It checks the inode type,
owner, mode, size and zero link count before publishing under the requested
name with `linkat(AT_EMPTY_PATH)`. An existing name, including a dangling
symlink, prevents publication. A kernel or filesystem lacking the required
operations causes a failed save. Directory durability across power loss
is outside this API. A save of a loaded encrypted identity also produces
a plain handle file.

## Wire format and checks

The [signer](sk.flex) supplies SHA-256 of exactly `msg[0..n)` as the FIDO
client data hash. For login the input is the SSH string containing the
session ID followed by the type-50 request through its public-key field.
The signature blob contains an SSH algorithm string, a signature string,
one byte of authenticated flags and the original big-endian uint32 counter.
The signature field contains two minimal positive SSH mpints for ECDSA or
the raw 64-byte Ed25519 signature. The authenticator response must fit the
37-byte authenticator-data format. Any relying-party counter tracking
belongs to the recipient.

Run these checks from the repository root.

```sh
set -e
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for pipeline in ir direct; do
    for test in sk-key sk; do
        "$compiler" --native-pipeline "$pipeline" "libs/ssh/tests/$test.flex" -o "$tmp/$test"
        env -i "$tmp/$test"
    done
done
python3 tests/ssh/sk.py "$compiler"
"$compiler" verify libs/ssh/proofs/sk.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [key tests](tests/sk-key.flex) include guard pages and a short encrypted
fixture. The [signature tests](tests/sk.flex) replay independently signed
assertions and SSH replies over private Unix socket pairs. The
[file interop test](../../tests/ssh/sk.py) uses Python's standard library
and a local `ssh-keygen` with synthetic identities. No test above accesses
a physical device or a user's credentials.

The [source contracts](proofs/sk.flex) cover selected bounds, application
prefix, flag and login gates, algorithm names and the Ed25519 signature
fields. They leave the complete parser and protocol composition, device
behavior, filesystem, timing, physical erasure and generated code outside
the verified claims.
