# SSH client configuration and identity discovery

Import `"ssh/config.flex"` to resolve one destination in a native Linux
client. The caller supplies an absolute home directory, local username,
destination alias and any command-line options. The resolver never runs
a command, consults the environment, performs DNS lookup, opens a private
key for reading or updates a trust store.

```sshconfig
Host lab-* !lab-public
    HostName %h.example.org
    User operator
    Port 2222
    IdentityFile "~/.ssh/%n signing key"
    ProxyJump ops@bastion:22
    ServerAliveInterval 30
    ServerAliveCountMax 3

Host *
    StrictHostKeyChecking yes
    ConnectTimeout 15
    UserKnownHostsFile ~/.ssh/known_hosts
```

For `Lab-A`, this resolves to `operator@lab-a.example.org` on port 2222.
The identity filename preserves the spelling `Lab-A`. `lab-public` skips
the first block entirely. Put specific rules ahead of defaults.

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
   `Port=2222` or `User "remote"`. Both return 1 on success.
3. Call `ssh_config_resolve(c,alias,config_path)` once. Pass 0 for
   `~/.ssh/config`, the literal string `"none"` to skip the file, or
   an explicit `-F` path to replace the default. Only the implicit file
   may be missing. An explicit path accepts `~/` and treats percent signs
   literally. No system configuration is merged.
4. Read the results only after resolution returns 1. Failed edits or
   resolution return 0 and leave the handle unusable. Getters return 0
   before success. A resolved handle rejects further edits.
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
| `ssh_config_known(c)` | One `UserKnownHostsFile`, default `~/.ssh/known_hosts` |
| `ssh_config_ask(c)` | 1 only for `StrictHostKeyChecking ask` with `BatchMode no`. The defaults are `ask` and `no`. |
| `ssh_config_batch(c)` | 1 for `BatchMode yes`, otherwise 0 |
| `ssh_config_timeout(c)` | `ConnectTimeout` in milliseconds, default 15000 |
| `ssh_config_interval(c)` | `ServerAliveInterval` in milliseconds, default 0 disables probes |
| `ssh_config_count(c)` | `ServerAliveCountMax` from 1 through 1000, default 3 |
| `ssh_config_jump(c)` | One `ProxyJump` of the form `[user@]host[:port]`, or 0 for unset or `none`. Enclose IPv6 in brackets. |
| `ssh_config_control(c)` | Expanded `ControlPath`, or 0 for unset or `none` |

Durations are decimal seconds or sequences with `s`, `m`, `h`, `d` and
`w` units, for example `1m5s`. The maximum is 2,147,483 seconds.
`ConnectTimeout` must be positive. The interval accepts zero.

**Always verify the server key before authentication.** An ask result
only permits an explicit interactive decision for an unknown host.
Changed or revoked keys, malformed trust data and verification errors
must stop the connection. `StrictHostKeyChecking` accepts only `yes` and
`ask`. `UserKnownHostsFile none` is rejected. Resolve a jump host with
its own handle and verify both peers independently. The [host reader](hosts.md),
[interactive verification](enroll.flex), [key loader](keys.md) and
[control socket](control-socket.flex) enforce their own file policies.

## Parsing and expansion

The first applicable value of each scalar wins, including zero and
`no`. CLI entries precede the file. Global entries and every matching
`Host` block participate in file order. Space-separated patterns match
the original unbracketed alias with ASCII case folding on both sides.
`*` matches zero or more bytes and `?` one. At least one positive
pattern must match. A matching `!` exclusion anywhere vetoes that block.
Changing `HostName` never triggers another pass.

`IdentityFile` is additive. Up to 16 distinct templates, including
`none`, are accepted. Exact duplicates and identical expanded paths
produce a single candidate. An explicit entry suppresses default
discovery. `none` contributes no path. Explicit paths can be absent at
resolution time. The key loader must validate the opened key.

With no explicit entry, discovery checks metadata for
`~/.ssh/id_ed25519` only. It returns a candidate for a singly linked
regular file owned by the effective user with mode 0400 or 0600 and
size 1–65536 bytes. Missing or unsafe default keys produce no candidate.
The check cannot establish a key's format or validity.

`HostName` accepts `%h` and `%n` for the input alias. IPv6 literals in
the alias and `HostName` can have enclosing brackets. Identity, known-hosts
and control paths accept a leading `~` for this user's home and the
following tokens. Inserted bytes are never expanded again.

| Token | Replacement |
| --- | --- |
| `%%` | Literal percent |
| `%h`, `%n` | Resolved host, original alias spelling |
| `%p`, `%r` | Decimal port, remote user |
| `%d`, `%u`, `%i` | Home, local user, effective numeric user ID |
| `%l`, `%L` | Kernel node name, its first label |
| `%j` | Bare jump host or an empty string |
| `%C` | OpenSSH's lowercase hexadecimal SHA-1 filename convention over `%l%h%p%r%j`. Never use it to authenticate a peer. |

Keywords ignore ASCII case. Use spaces, tabs or an optional `=` between
the keyword and value. Single or double quotes group text. A backslash
can escape a space, either quote, a hash or another backslash. A hash
at a field boundary starts a comment. LF, CRLF and an unterminated final
line are supported. Other ASCII controls, DEL, malformed quoting and
extra fields fail. Paths reject unknown tokens, `~other`, dollar signs
and backticks. There is no shell, environment substitution or filename
globbing. Unsupported directives, including `Include`, `Match`,
`ProxyCommand`, `LocalCommand` and `IgnoreUnknown`, fail even in an
inactive block. Use a separate `-F` file for this subset.

## File policy and bounds

For configuration and implicit identity discovery, directory traversal
rejects symlinks in every component and keeps the containing directory
open during lookup. That directory and the config file must belong to
the effective user or root and forbid group and other writes. The config
file must be owner-readable, regular, singly linked and free of special
mode bits. Choose trusted ancestors. The resolver checks the opened
descriptor before and after the read, compares size and timestamps and
requires EOF at the reported size. It creates no files or directories.

The file limit is 1 MiB. Lines and `-o` arguments are at most 16 KiB.
An individual pattern allows 1023 bytes after `!`. Host names allow
254 bytes, usernames 255, and unexpanded and expanded paths 4095.
Paths exceeding the system socket-address limit can still fail when
used by the control client. The resolver never truncates an option.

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
[native tests](tests/config.flex) through both pipelines. It uses
temporary files, randomized patterns and fixed `ssh -G` comparisons.
The [contracts](proofs/config.flex) check selected scanner bounds,
trust and batch decisions, first-value precedence, rejection handling,
numeric limits, metadata checks and identity indexing. They leave the
complete parser, filesystem behavior and emitted machine code to tests
and independent review.
