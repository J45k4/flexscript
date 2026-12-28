# SSH client configuration and identity discovery

Import `"ssh/config.flex"` to resolve one SSH destination in a native Linux
client. The caller supplies an absolute home directory, local username,
destination alias and any command-line options. The resolver never runs
a command, reads the environment, performs DNS lookup, opens an identity
for authentication or updates a trust store.

```sshconfig
Include conf.d/*.conf

Host lab-* !lab-public
    HostName %h.example.org
    User operator
    Port 2222
    IdentityFile "~/.ssh/%n signing key"
    CertificateFile ~/.ssh/%n-cert.pub
    ProxyJump ops@edge:22,bastion

Match host *.example.org originalhost lab-* user operator
    ServerAliveInterval 30
    ServerAliveCountMax 3

Match all
    StrictHostKeyChecking yes
    ConnectTimeout 15
    UserKnownHostsFile ~/.ssh/known_hosts
```

With no earlier override, `Lab-A` resolves to `operator@lab-a.example.org`
on port 2222. The identity and certificate names keep the spelling `Lab-A`.
The exclusion keeps `lab-public` out of the first block. Put specific rules
before defaults.

## Calling the library

```flex
import "ssh/config.flex";

fn client_config(home,local_user,alias) {
    let c=ssh_config_new(home,local_user);
    if !c {return 0;}
    if !ssh_config_set(c,"Port","2200") || !ssh_config_option(c,"BatchMode=yes")
        || !ssh_config_resolve(c,alias,0) {return ssh_config_free(c);}
    return c;
}
```

1. `ssh_config_new(home,local_user)` returns a new handle or 0.
2. Apply options in command-line order. `ssh_config_set(c,key,value)`
   takes an already decoded value, including any spaces in a path.
   `ssh_config_option(c,option)` parses one `-o` argument, such as
   `Port=2222` or `User "remote"`. Both return 1 on success. `Host`, `Match`
   and `Include` belong in files.
3. Call `ssh_config_resolve(c,alias,config_path)` once. Pass 0 to read
   `~/.ssh/config` and then `/etc/ssh/ssh_config`. Either implicit file may
   be absent. An explicit `-F` path replaces **both** files and must exist.
   The literal string `"none"` skips both. An explicit path accepts `~/`
   and treats percent signs literally. Skipping configuration leaves
   default identity discovery enabled.
4. Read the results only after resolution returns 1. Failed edits or
   resolution return 0 and leave the handle unusable. All getters return
   0 before success. A resolved handle rejects further edits.
5. Call `ssh_config_free(c)` on all paths. It accepts 0 and returns 0.
   The handle owns all returned strings. Treat them as read-only and
   discard the pointers before release.

All string arguments must be readable, stable and NUL-terminated during
the call. The resolver copies retained values. Use one owner per handle.

| Getter | Directive and default |
| --- | --- |
| `ssh_config_host(c)` | `HostName` or the original alias, folded to lowercase ASCII. IPv6 has no enclosing brackets. |
| `ssh_config_user(c)` | `User` or the local username |
| `ssh_config_port(c)` | `Port` from 1 through 65535, default 22 |
| `ssh_config_identity(c,index)` | Zero-based `IdentityFile` candidates in order, then 0 |
| `ssh_config_explicit_identities(c)` | 1 for an explicitly supplied list, even if `none` left it empty. Automatic discovery returns 0. |
| `ssh_config_certificate(c,index)` | Separate zero-based `CertificateFile` list, then 0 |
| `ssh_config_explicit_certificates(c)` | 1 when a matching `CertificateFile` was supplied, including `none` |
| `ssh_config_agent(c)` | Expanded `IdentityAgent` path, literal `none` to disable, literal `SSH_AUTH_SOCK` for the caller to resolve, or 0 if unset |
| `ssh_config_identities_only(c)` | `IdentitiesOnly yes` restricts agent selection to configured identities. Default 0. |
| `ssh_config_known(c)` | One `UserKnownHostsFile`, default `~/.ssh/known_hosts` |
| `ssh_config_ask(c)` | 1 only for `StrictHostKeyChecking ask` with `BatchMode no`. The built-in defaults are `ask` and `no`. |
| `ssh_config_batch(c)` | 1 for `BatchMode yes`, otherwise 0 |
| `ssh_config_timeout(c)` | `ConnectTimeout` in milliseconds, default 15000 |
| `ssh_config_interval(c)` | `ServerAliveInterval` in milliseconds, default 0 disables probes |
| `ssh_config_count(c)` | `ServerAliveCountMax` from 1 through 1000, default 3 |
| `ssh_config_jump(c)` | Comma-separated `ProxyJump` route, or 0 for unset or `none` |
| `ssh_config_control(c)` | Expanded `ControlPath`, or 0 for unset or `none` |
| `ssh_config_master(c)` | `ControlMaster` returns 0 for `no` (default), 1 for `yes`, 2 for `auto` |
| `ssh_config_persist(c)` | `ControlPersist` returns 0 for `no` (default), −1 for `yes` or a zero duration, otherwise positive milliseconds |
| `ssh_config_compression(c)` | 1 for `Compression yes`, default 0 |
| `ssh_config_tty(c)` | `RequestTTY` returns 0 for `auto` (default), 1 for `no`, 2 for `yes`, 3 for `force` |
| `ssh_config_kex(c)` | Ordered `KexAlgorithms` string, or 0 for transport defaults |
| `ssh_config_hostkeys(c)` | Ordered `HostKeyAlgorithms` string, or 0 for transport defaults |

Durations are decimal seconds or sequences with `s`, `m`, `h`, `d` and
`w` units, for example `1m5s`. The maximum is 2,147,483 seconds.
`ConnectTimeout` must be positive. The interval accepts zero.

**Always verify the server key before authentication.** An ask result
only permits an explicit interactive decision for an unknown host.
Changed or revoked keys, malformed trust data and verification errors
must stop the connection. `StrictHostKeyChecking` accepts only `yes` and
`ask`. `UserKnownHostsFile none` is rejected. The [host reader](hosts.md),
[interactive verification](enroll.flex), [key loader](keys.md) and
[control socket](control-socket.flex) enforce their own file policies.

## Rules and precedence

The first applicable value of each scalar wins, including zero and
`no`. Command-line entries precede the user file, which precedes system
defaults. Global entries and every matching block participate in order.
Each file starts active. A new `Host` or `Match` starts a new block.
Changing `HostName` never triggers another pass.

* `Host` uses space-separated patterns over the original unbracketed
  alias. The resolver keeps its existing ASCII case folding on both
  sides. This can match a differently capitalized alias that OpenSSH
  skips during its initial `Host` pass.
* `Match` combines criteria with logical AND. `host` sees the current
  expanded `HostName`, `originalhost` the original alias, `user` the
  remote user selected so far or the local user, and `localuser` the
  local user. Host comparisons fold ASCII case. User comparisons are
  case-sensitive. Use `Match all` alone to restart an unconditional block.
* Each criterion takes a comma-separated pattern list. Both
  `Match user alice,bob` and `Match user=alice,bob` work. Prefix a
  criterion with `!` to invert its result. For example, `!user root`
  accepts a non-root login. The pattern list `user !root` has no
  positive match and therefore never qualifies.
* For both block types, `*` matches zero or more bytes and `?` one.
  A matching `!pattern` vetoes its entire list, even if a positive
  pattern matches. Other `Match` criteria, including `exec`, are errors.

### Include

`Include` takes one or more paths or patterns. The resolver expands
each argument in order and processes its matches in bytewise lexical
order over full paths. Relative names start in `~/.ssh` for user and
explicit `-F` files, or `/etc/ssh` for system files, even in a nested
include. A user include can start with `~/`. System includes cannot.
Percent signs in include names are literal. A missing name or unmatched
pattern contributes no options.

Wildcards stay inside one path component. The case-sensitive matcher
accepts `*`, `?`, byte sets and ranges such as `[a-z]`, and negated
sets such as `[!0-9]`. A leading dot must appear literally in the pattern.
There is no recursive `**` search or locale-specific character class.
An inactive block checks include syntax without opening files. On return
from an include, the calling block resumes with its previous active state.
A child cannot turn a subsequent parent directive on or off.

### Jumps and executable directives

`ProxyJump` takes up to eight comma-separated `[user@]host[:port]`
entries. Use brackets around IPv6, for example
`ops@edge:2222,admin@[2001:db8::1]:22`. Each port is one to five decimal
digits from 1 through 65535. Empty hops, URI syntax, unbracketed IPv6,
options, command fragments and mixed `none` lists are errors. Resolve
and authenticate each gateway independently, then verify the destination.

`ProxyCommand` shares the first-value slot with `ProxyJump`. The resolver
accepts `none` and a literal `ssh -W %h:%p gateway` or
`ssh -W [%h]:%p user@gateway`. It converts the latter forms to a single
native jump, with the gateway port supplied by its own configuration.
It never starts `ssh` or a shell. Extra arguments, other commands,
`LocalCommand`, `RemoteCommand` and `KnownHostsCommand` are rejected.

### Algorithms and other switches

Use comma-separated, case-sensitive names in preference order. The
resolver calls the [same validator as the transport](algorithms.flex).
Empty, unknown and duplicate entries fail, as do list modifiers.

* `KexAlgorithms` accepts `mlkem768x25519-sha256` and `curve25519-sha256`.
* `HostKeyAlgorithms` accepts `ssh-ed25519`, `ecdsa-sha2-nistp256`,
  `rsa-sha2-512`, `rsa-sha2-256` and each name with
  `-cert-v01@openssh.com` appended.

`AddressFamily any` and explicit `no` for the following disabled options
are accepted. Requests to enable them fail.

```text
AddKeysToAgent CanonicalizeHostname CheckHostIP ForwardAgent ForwardX11
ForwardX11Trusted GSSAPIAuthentication HostbasedAuthentication
PermitLocalCommand ProxyUseFdpass UpdateHostKeys VerifyHostKeyDNS
```

Unsupported options fail even in inactive user blocks. An inactive system
block may contain distribution-specific directives such as a proxy helper
for unrelated address types. They are skipped. Unsupported active system
settings fail resolution, including any unsupported proxy a destination
would need. Use a dedicated `-F` file for a system with incompatible defaults.

## Identity discovery and expansion

`IdentityFile` and `CertificateFile` are additive. Each accepts up to
16 distinct templates, including `none`. Exact duplicates and identical
expanded paths produce a single candidate. `none` contributes no path.
An explicit list suppresses its corresponding automatic discovery,
including when the list is empty after expansion. Explicit paths can be
absent at resolution time. The key loader validates the opened key.

Without `IdentityFile`, discovery checks metadata in order for
`~/.ssh/id_ed25519`, `~/.ssh/id_ecdsa` and `~/.ssh/id_rsa`. It returns
only singly linked regular files owned by the effective user with mode
0400 or 0600 and size 1–65536 bytes. Missing or unsafe keys are skipped.
Discovery cannot establish a key's format or validity. The resolver
returns only explicitly configured certificate files. The authentication
layer can use the explicit flag to decide whether to try sibling certificates.

`HostName` accepts `%h` and `%n` for the input alias. IPv6 literals in
the alias and `HostName` can have enclosing brackets. Identity, certificate,
agent, known-hosts and control paths accept a leading `~` for this user's
home and the following tokens. Substituted bytes are never expanded again.

| Token | Replacement |
| --- | --- |
| `%%` | Literal percent |
| `%h`, `%n` | Resolved host, original alias spelling |
| `%p`, `%r` | Decimal port, remote user |
| `%d`, `%u`, `%i` | Home, local user, effective numeric user ID |
| `%l`, `%L` | Kernel node name, its first label |
| `%j` | Bare host of the final jump, or an empty string |
| `%C` | OpenSSH's lowercase hexadecimal SHA-1 filename convention over `%l%h%p%r%j`. Never use it to authenticate a peer. |

Keywords ignore ASCII case. Use spaces, tabs or an optional `=` between
the keyword and value. Single or double quotes group text. A backslash
can escape a space, either quote, a hash or another backslash. A hash
at a field boundary starts a comment. LF, CRLF and an unterminated final
line are supported. Other ASCII controls, DEL, malformed quoting and
extra fields fail. Template paths reject unknown tokens, `~other`, dollar
signs and backticks. Only `Include` expands filename patterns.

## File policy and bounds

For user configuration and implicit identity discovery, directory
traversal rejects symlinks in every component and keeps the containing
directory open during lookup. That directory and the config file must
belong to the effective user or root and forbid group and other writes.
Choose trusted ancestors. Config files must be owner-readable, regular,
singly linked and free of special mode bits. The resolver checks each
opened descriptor before and after the read, compares size and timestamps
and requires EOF at the reported size. It creates no files or directories.

System files require root ownership and protected directories throughout
the path. A single system-owned leaf symlink is allowed for packaged
drop-ins. The resolver reads its target and repeats the checks on the
target path. Directory symlinks and further leaf links fail. If a user
namespace exposes the filesystem root with overflow UID 65534, the
resolver also accepts that UID for system files and requires read-only
mounts for every traversed directory and the opened file.

The resolver rejects active include cycles by device and inode. Returning
from a file permits a later, separate include of it. One resolution has
the following limits. Failure never publishes a partial configuration.

| Resource | Limit |
| --- | --- |
| File size and total bytes read | 1 MiB per file, 4 MiB total |
| File visits and nesting | 256 visits including roots and repeats, 16 nested includes below a root |
| Include arguments and wildcard expansion | 512 arguments, 8 wildcard components per path, 256 candidate paths across all globs |
| Directory traversal | 16,384 directory records, 1 MiB of accumulated parent path lengths including separators |
| Lines and `-o` arguments | 16 KiB |
| Host or Match pattern, Include component | 1023 bytes |
| Hostname and username | 254 and 255 bytes respectively |
| Expanded and raw paths, entire jump list | 4095 bytes each |

A path shorter than these limits can still exceed the platform's Unix
socket-address limit. The resolver never truncates an option.

## Checks

From the repository root, with a current compiler and OpenSSH installed,
run

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
python3 tests/ssh/config.py "$compiler"
"$compiler" verify libs/ssh/proofs/config.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [offline driver](../../tests/ssh/config.py) compiles and runs the
[native tests](tests/config.flex) through both pipelines in raw and checked
modes. File tests run in raw mode with private user and system trees.
Only fixed, non-executing fixtures go to `ssh -G`. Add `--arm64` after
the compiler argument to run the raw cases under QEMU user mode as well.
This exercises the syscall adapter without testing physical hardware.

The [contracts](proofs/config.flex) check selected scanner bounds,
trust and batch decisions, first-value precedence, rejection handling,
numeric limits, metadata, identity and certificate indexing, Match
conjunction, native proxy target spellings, directory record bounds,
bracket-expression bounds, one glob step, resource accounting and a
one-ancestor cycle check. Tests and review still cover the full glob
loop, complete parser, filesystem behavior and emitted machine code.
