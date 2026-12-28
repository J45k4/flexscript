# OpenSSH user identities

Use [`ssh/identity.flex`](identity.flex) to authenticate a client from a
[resolved configuration](config.md). The file API takes no command line,
environment or agent socket. **Verify the signed server identity first.**
These calls return 1 only after a final SSH authentication success. A
failed login returns 0. Keep one owner of the session and its configuration.

This example opens a direct connection using the resolved transport
options and the configured known-hosts file. The caller owns the returned
session and closes it with `ssh_close`. A configured jump requires the
routing layer.

```flex
import "ssh/connection.flex";
import "ssh/identity.flex";

fn login(c) {
    let s=ssh_connect_config(c);
    if !s {return 0;}
    if !ssh_verify_host(s,ssh_config_known(c)) || !ssh_auth_config(s,c) {
        return ssh_close(s);
    }
    return s;
}
```

| Call | How the client chooses a key |
| --- | --- |
| `ssh_auth_config(s,c)` | Offer private file identities for `ssh_config_user(c)` in resolved order. |
| `ssh_auth_config_agent(s,c,path)` | Import [`ssh/identity-agent.flex`](identity-agent.flex) and supply a trusted local agent socket path. |
| `ssh_auth_key(s,user,path,pass,n)` | Import [`ssh/auth.flex`](auth.flex) for a single explicit private key and a supplied passphrase. |
| `ssh_auth_key_mfa(s,user,path,pass,n)` | Import [`ssh/mfa.flex`](mfa.flex) to allow keyboard-interactive continuation on the terminal after a signed first factor. |
| `ssh_auth_key_mfa_fd(s,user,path,pass,n,input,output)` | Same first factor, using [application-managed prompts](mfa.md#app-managed-prompts) for the continuation. |

The explicit file calls never search for other keys or certificates and
never prompt for a key passphrase. Supply exactly `n` bytes, up to 1 MiB,
or `0,0` for a plain key. The caller keeps ownership of the passphrase
and must wipe it after use. A local file or passphrase error before the
service request leaves the trusted session available to retry. These
calls preserve the direct signed request for Ed25519 and query the
server before signing with P-256 or RSA. The separate [seed loader](keys.md),
`ssh_auth_seed` and [raw agent APIs](agent.md) still use Ed25519.

## Ordered offers and certificates

* Automatic discovery considers safe `~/.ssh/id_ed25519`, `id_ecdsa` and
  `id_rsa` files in order. An explicit `IdentityFile` list replaces those
  defaults. Missing, unsafe or unsupported files are skipped. The client
  keeps a single checked snapshot from the initial offer through signing.
* For each ordinary key, try the matching [OpenSSH v01 user
  certificates](hostkey.md) in `CertificateFile` order, then the ordinary
  key. Without a configured list the client looks for `KEY-cert.pub`.
  `CertificateFile none` suppresses automatic discovery. A configured
  certificate list alone does not require the server to use a certificate.
* A certificate must be a correctly framed **user** certificate, carry a
  valid signature by its embedded issuer and name the exact ordinary
  public key. An RSA, P-256 or Ed25519 issuer may sign any supported
  subject. The server decides issuer trust, permitted principals, validity
  at login time, revocations and user restrictions. A user certificate
  conveys no host trust.
* The unsigned request must receive a byte-for-byte `SSH_MSG_USERAUTH_PK_OK`
  for its algorithm and key blob. Only an ordinary refusal still listing
  `publickey` allows another offer. RSA tries `rsa-sha2-512`, then
  `rsa-sha2-256`, including their respective certificate names. The
  `ssh-rsa` key encoding never selects a SHA-1 signature.
* An accepted encrypted identity prompts once on the controlling terminal,
  with echo disabled and a 4096-byte limit. `BatchMode yes` skips encrypted
  files before any offer. A wrong passphrase, cancellation, malformed
  reply, signing error or rejected signed request ends login. Only an
  explicit [MFA](mfa.md) call or `--auth key-mfa` can continue from partial
  success to keyboard-interactive.
* All offers, prompts, signing and replies share the authentication
  deadline. CPU work may delay return. Allow a longer timeout for large
  RSA keys or high bcrypt costs, especially on slower systems.

## Local agent

Pass an explicit socket path to `ssh_auth_config_agent`. The library
never reads `SSH_AUTH_SOCK` itself. The [CLI](cli.md#login) can resolve
that setting for an agent login. The agent retains the private material.

An explicit `IdentityFile` list in agent mode names **public** key or
certificate files. The client checks only the listed identities. With
`IdentitiesOnly yes` and no explicit list, it uses the `.pub` siblings
of the safely discovered default identities. Neither mode enumerates
the agent. An empty allowlist permits no keys.

Otherwise the client reads one bounded agent reply, validates its framing
and considers up to 16 recognized identities in agent order. Each selected
key is validated before its offer. With a configured certificate list,
a certificate returned by the agent must match an entry byte for byte.
This also works for agents holding a certificate alone. An explicitly
listed `IdentityFile` certificate is already selected. For an ordinary
public file `KEY.pub`, the implicit sibling is
`KEY-cert.pub`. The client requests the precise RSA SHA-2 algorithm with
agent flag 4 or 2 and verifies each returned signature before transmission.
Trust the local socket with the userauth message. The client does not
forward the agent or manage its keys.

## File and signing policy

The [private file policy](keys.md#file-policy) applies to all algorithms.
Use a trusted directory and a singly linked regular file owned by the
effective user, with mode 0400 or 0600. The final path component must
not be a symlink. Public files allow the effective user or root as owner
and forbid group or other writes. They contain one public-key line with
matching textual and wire names, optionally surrounded by comments and
blank lines. File size is bounded at 65536 bytes and a public line at
16384 bytes. The client checks opened descriptors before and after the
read and requires EOF at the declared length.

Supply one armored `openssh-key-v1` key using either `none` or
`aes256-ctr` with bcrypt, a 16-byte salt and 1–256 rounds. The
[parser](identity-key.flex) checks both checkints, the inner and outer
public fields, the comment and exact ascending padding. **CTR encryption
does not authenticate the file.** The checks cannot establish key origin
or detect every possible change to a comment.

* Ed25519 rederives the public key from the seed. P-256 requires
  `ecdsa-sha2-nistp256`, a canonical positive private scalar and its
  matching uncompressed point. The [P-256 signer](../crypto/p256.flex)
  uses SHA-256 and deterministic RFC 6979 nonces.
* [RSA signing](identity-rsa.flex) accepts two-factor keys with 2048–8192
  significant modulus bits and odd public exponents from 3 to 4294967295.
  Each factor and the CRT coefficient must fit half the modulus byte
  length rounded up to a 32-bit digit. The signer checks the product,
  private exponent range and congruences, and inverse coefficient. It
  uses RFC 8017 PKCS#1 v1.5 encoding with SHA-512 or SHA-256, fresh
  kernel randomness for message and exponent blinding, and fixed-width
  private exponent windows that read every table entry. These consistency
  checks do not certify primality or how the key was generated.
* The client signs the session ID and exact userauth request. It checks
  the resulting ordinary signature algorithm, key and message with the
  [public verifier](hostkey.md) before appending any signature to the
  SSH packet. Private workspaces are wiped before release. This is no
  guarantee of constant-time execution or erasure of compiler temporaries,
  registers, swap or dumps.

## Reproduce the checks

From the checkout root, run as an unprivileged user with Python, OpenSSH
client tools and `sshd` available. The [driver](../../tests/ssh/identity.py)
builds the [native tests](tests/identity.flex), encrypted fixture peer and
client on both the IR and direct backends. It uses disposable keys and
certificates, an isolated foreground agent, private PTYs, socketpairs
and loopback OpenSSH servers. It checks the complete RSA encoding with
an independent public operation and exercises SHA-256-only server policy,
passphrase failures, altered fields, certificate-only agents, certificate
selection and MFA. The native tests also check truncated inputs against an
inaccessible page and verify that the decrypted record is wiped.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
python3 -B tests/ssh/identity.py "$compiler"
"$compiler" verify libs/ssh/proofs/identity.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [source contracts](proofs/identity.flex) cover selected trust and
input gates, workspace and frame sizes, batching, signature binding,
subject comparisons, offer retries, agent framing and RSA digit operations.
They leave full parsing, cryptographic correctness, OS behavior, timing,
the compiler and the end-to-end protocol outside their scope.
