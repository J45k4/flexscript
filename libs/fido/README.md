# Native security keys

`import "fido";` provides USB CTAP2 enrollment, assertions and one-use
approvals in Flexscript. The Linux x86-64 tools use kernel system calls and
the [native cryptography library](../crypto/README.md). No FIDO daemon, C
FIDO library, SSH program or crypto shared library is required by these
tools. [Server-side WebAuthn](../../docs/web-services.md#passkeys) can be
imported independently and does not open a device.

**Experimental.** The integration suite uses a virtual authenticator.
Check your specific USB key, firmware and PIN policy before relying on
them. Keep a second enrolled credential and a tested recovery path.

## Build and find a key

From the checkout root, use a current Flexscript compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build
flexscript libs/fido/examples/keygen.flex -o build/flexkey
flexscript libs/fido/examples/approve.flex -o build/flexapprove
flexscript libs/fido/examples/git-sign.flex -o build/flexgit-sign
flexscript libs/ssh/examples/client.flex -o build/flexssh
build/flexkey list
build/flexkey info /dev/hidraw3
```

Substitute a device from the list. An empty list means no compatible
USB interface was accessible. Check that the key is connected and that
your account can read and write its hidraw device. Discovery checks the
USB report descriptor. Opening a device checks it again and negotiates CTAPHID.
Use a trusted USB key with read/write access for your account. The
[transport](hid.md) accepts unnumbered 64-byte FIDO HID reports. NFC,
Bluetooth, legacy U2F and management of discoverable credentials are
outside this profile.

## Enroll separate credentials

`flexkey create DEVICE es256|ed25519 touch|uv|pin RP LABEL OUTPUT` creates
a non-discoverable credential and checks a second, fresh assertion before
publishing the handle. Confirm both operations. ES256 uses P-256. Ed25519
requires device support. Choose an application-specific RP and a short,
printable label without spaces.

| Mode | Required confirmation |
| --- | --- |
| `touch` | User presence, for SSH or Git |
| `uv` | User presence and verification on the authenticator, such as a fingerprint |
| `pin` | User presence and verification using an existing [client PIN](pin.md) |

PIN input is hidden on the controlling terminal. Supply NFC-normalized
UTF-8, at least four characters and at most 63 bytes. A wrong PIN can
consume a device retry. The tools do not set a PIN, retry a failed PIN,
or cache a token. The authenticator can require stronger verification
than the selected mode.

Use a private directory outside the repository or guest root. Keep the
handle with the key's recovery information. Its opaque credential ID is
needed for future use. The private signing key remains with the device.
Handles are plain, single-link, owner-only regular files. Creation uses
`O_TMPFILE` and exclusive publication at mode 0600. It fails on unsupported
filesystems or existing destination names. Reads allow mode 0400 or 0600
and reject final symlinks. Control the parent directory and enrollment
mapping as well as file permissions.

### SSH

```sh
build/flexkey create /dev/hidraw3 es256 pin ssh: alice "$HOME/.ssh/login_sk"
build/flexkey public "$HOME/.ssh/login_sk"
```

The two commands print the same OpenSSH public line. Provision that line
through a trusted channel. To enforce verification on an OpenSSH server,
prefix its authorized key entry with `verify-required `. Once the server
has the key and the client trusts the host key, connect with the
[native client](../ssh/cli.md).

```sh
build/flexssh --auth sk --pin --device /dev/hidraw3 -i "$HOME/.ssh/login_sk" alice@host
```

Omit `--pin` for touch or built-in verification. `--auth sk-mfa` also
allows keyboard-interactive after server partial success. The server
determines which factors are mandatory. See [SSH keys](../ssh/sk.md)
and [keyboard-interactive MFA](../ssh/mfa.md).

### Passwordless applications and release approvals

```sh
build/flexkey create /dev/hidraw3 es256 pin flex:login:demo alice /private/demo-login
build/flexapprove login /dev/hidraw3 pin flex:login:demo /private/demo-login alice

build/flexkey create /dev/hidraw3 es256 pin flex:release:prod alice /private/prod-release
build/flexapprove release /dev/hidraw3 pin flex:release:prod /private/prod-release v1.2.0 ./release.bin
```

Choose the trusted account, RP, record and target in the invoking service.
Both commands require verification. The login command prints the verified
account and the release command prints the exact SHA-256 digest in hex.
Check for exit status zero **and** the expected output. Deploy only the
immutable content matching that digest. Reopening an unchecked path after
approval can select different bytes. This helper performs no deployment.

The terminal shows the RP, action, subject and digest before confirmation.
A normal security key confirms presence and verification, without its own
trusted display of transaction details. Use a trustworthy host. Each CLI
process uses a fresh random challenge and the registration counter as a
floor. For durable counter tracking use the server API below.

The optional Linux-hosted FlexOS console uses independent `flexos:login`
and `flexos:grant` records. The latter authorizes `fs.read` for a named
application and the exact SHA-256 of its source. See `SECURITY-KEY.md` in
the FlexOS checkout. Bare-metal USB is outside the hosted adapter.

### Stock Git

Use a separate `ssh:git` identity. One accessible security key must be
connected. This example selects the native signer for one Git command.

```sh
build/flexkey create /dev/hidraw3 es256 pin ssh:git alice "$HOME/.ssh/git_sk"
git -c gpg.format=ssh -c gpg.ssh.program="$PWD/build/flexgit-sign" \
    -c user.signingkey="$HOME/.ssh/git_sk" commit -S -m 'Signed change'
```

The helper implements the signing half of Git's SSH interface
(`-Y sign -n git -f IDENTITY [FILE]`). Only a plain `ssh:git` handle
is accepted. A file input produces a new `FILE.sig`. Stdin input produces
armor on stdout. For verification, use a separately trusted public key
with [native flexgit](../git/README.md#sign-and-verify-a-commit-with-a-usb-security-key)
or stock Git's usual SSH verifier and allowed signers file. Keep the
signing-only program scoped to signing. The native `flexgit` CLI also
supports direct signed commits and requires no Git or SSH subprocess for
those operations. The full Git CLI retains its existing HTTP dependencies.

## Library guide

A successful `fido_open(path,timeout_ms)` returns a handle for exclusive,
serialized use. Free it with `fido_close(dev)`. Each exchange has its
own timeout and can use a cancellation descriptor. Read the
[ownership and cancellation rules](hid.md) before sharing file descriptors.

* `fido_enroll(dev,rp,user,user_n,name,alg,resident,uv,pin,pin_n)` returns
  a credential or zero. Pass an opaque 1–64 byte account handle,
  a UTF-8 name up to 64 bytes, COSE algorithm −7 or −8, and boolean
  `resident` and `uv` flags. A discoverable credential still uses a
  supplied ID on this client's assertion path. Use `0,0` for no PIN.
  A supplied PIN always requests verification. Wipe caller-owned PINs.
* `fido_make_credential` performs only the creation step. Its `_ex`
  variant accepts one additional exclusion ID and byte length. The
  client accepts none or packed attestation, checks a packed self
  signature and discards certificate chains. **No manufacturer or
  device identity is established.** Use `fido_enroll` for a separate
  proof of possession before trusting a new record.
* `fido_cred_data(c)` and `fido_cred_size(c)` expose the registration
  authenticator data. Store those bytes with the account and RP and
  reconstruct an owned copy with `fido_cred_parse(rp,data,n,uv)`.
  The ID, key and COSE accessors borrow read-only data until
  `fido_cred_free(c)`. The optional [file adapter](store.flex) provides
  `fido_store(path,c)` and `fido_load(path,rp,uv)`.
* `fido_assert(dev,c,hash32,uv,pin,pin_n,previous,out72)` checks the
  assertion against the selected credential and RP and returns the
  verified counter or −1. Zero is valid for a counterless device. Use
  the registration counter initially. Output contains the 64-byte raw
  signature, signed flags, four big-endian counter bytes and three zero
  bytes. This compact format excludes signed extensions. All pointer
  arguments must refer to valid, stable storage with disjoint outputs.

### One-use approvals

For an application or deployment service, use the [approval API](approval.flex)
instead of accepting an arbitrary client-supplied hash.

1. Select the trusted credential, `fido_login_kind()` or
   `fido_release_kind()`, a nonempty subject and a SHA-256 content
   digest for releases (zero pointer for login). The credential must
   have been enrolled with user verification for the corresponding RP.
2. Keep `req=fido_request(c,kind,subject,digest,now,ttl)` private. Use a
   trusted millisecond clock and lifetime of 1–300000 ms. Reject zero.
   Send only the 48 bytes at `fido_challenge(req)` and the agreed action
   details to the authorized signer over an authenticated channel.
3. After confirming the expected action, the signer calls
   `fido_respond(dev,c,kind,subject,digest,challenge,48,pin,pin_n,out72)`
   and sends the 72 bytes only on success. The signed input binds the
   credential, RP, action, subject, digest, issue and expiry times and
   32 random bytes through a deterministic CBOR encoding.
4. Call `fido_finish(req,c,kind,subject,digest,now,previous,raw,n)` with
   the server's original action and current clock. Every attempt consumes
   the request. Reject negative results. Serialize consumption, persist
   the returned counter atomically and check current account permission
   before acting. Finally call `fido_request_free(req)`.

## Tests and proofs

```sh
FLEXSCRIPT=build/stage2 tests/fido/run.sh
INTEROP=1 FLEXSCRIPT=build/stage2 tests/fido/run.sh
```

The standard run checks both native pipelines, static examples and
[source contracts](proofs/README.md). Set `PROOFS=0` for a run without
the verifier. Interoperability additionally uses Python with
`cryptography`, Git, OpenSSH client tools and a local `sshd`, disposable
credentials, private socket pairs and a loopback-only server. Set
`FLEXOS_DIR` to a matching FlexOS checkout to include its hosted checks.
