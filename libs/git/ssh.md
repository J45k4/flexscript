# Git over SSH

The Linux x86-64 `flexgit` client runs `ls-remote`, `clone`, `fetch`,
`pull` and `push` over [native SSH](../ssh/README.md). It never starts
a local SSH executable, Git process or shell. The SSH server must support
the standard `git-upload-pack` and `git-receive-pack` exec requests.

## Choose a build

The [static entry point](../../tools/flexgit-ssh.flex) supports SSH and
local repositories. Build it from the project root using a compiler
[bootstrapped from this checkout](../../docs/bootstrapping.md).

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build
build/stage2 tools/flexgit-ssh.flex -o build/flexgit-ssh
build/flexgit-ssh --version
```

This uses the same CLI and Git implementation as `tools/flexgit.flex`.
A [compile-time extension](no-http.flex) makes the HTTP transport entry
points return an explicit error. The compiler drops the unused foreign
calls, so the resulting Linux x86-64 ELF needs no dynamic loader or
shared libraries. A remote configured with an HTTP or HTTPS URL still
fails as a web remote. There is no local-path fallback.

The full `flexgit` build keeps Smart HTTP(S), including its existing
system resolver and TLS dependencies. Both builds use the same native
SSH implementation. The commands below work with either binary.

## Configure a destination

Obtain the server key or host CA through an independent trusted channel.
Install it in [known_hosts](../ssh/hosts.md) for the **resolved host and
port**. For the example below the lookup name is `[git.example.org]:2222`.
For port 22 it is just `git.example.org`. Unknown, changed or revoked
keys stop the connection before login. The client never enrolls a host,
even with `StrictHostKeyChecking ask`.

Put a host entry in `~/.ssh/config`. Keep the private key in a trusted
directory, owned by your account, with mode 0400 or 0600.

```sshconfig
Host project
    HostName git.example.org
    Port 2222
    User git
    IdentityFile ~/.ssh/project
    BatchMode yes
    ConnectTimeout 20
```

```sh
build/flexgit ls-remote project:team/repo.git
build/flexgit clone project:team/repo.git
build/flexgit -C repo fetch origin main
build/flexgit -C repo pull origin main
build/flexgit -C repo push origin HEAD:review
build/flexgit -C repo push --delete origin review
```

The [configuration resolver](../ssh/config.md) reads the user file, then
`/etc/ssh/ssh_config`. Explicit URL user and port values take precedence.
`ProxyJump` uses independently verified file-key logins for each gateway.
Every operation opens a fresh route and one destination channel with no
PTY. There is no agent forwarding or control-socket reuse.

File login follows [ordered identity and certificate offers](../ssh/identity.md).
With no `IdentityFile` directives the resolver considers the standard
Ed25519, P-256 and RSA filenames. An accepted encrypted key can prompt
on the controlling terminal. `BatchMode yes` skips encrypted files.
Git transport does not request password or keyboard-interactive login.

| Environment variable | Effect |
| --- | --- |
| `FLEXGIT_SSH_CONFIG` | An absolute or `~/` configuration file replaces both default files. `none` skips both. |
| `FLEXGIT_SSH_KNOWN_HOSTS` | Override the destination's `UserKnownHostsFile`. The default is `~/.ssh/known_hosts`. |
| `FLEXGIT_SSH_IDENTITY` | Supply the destination's first `IdentityFile`. Additional configured entries retain their order. |
| `FLEXGIT_SSH_AUTH` | Default `key` uses files. Set `agent` to request a local agent explicitly for the destination. |

Agent mode uses the configured `IdentityAgent` or `SSH_AUTH_SOCK`.
`IdentityAgent none` disables it. In this mode explicit identity paths
name **public** keys or certificates. `IdentitiesOnly yes` restricts the
agent to the allowed identities. No agent socket is contacted in file mode.

Supply an absolute `HOME`. The local user comes from `USER`, `LOGNAME`
or the effective UID in `/etc/passwd`. Resolved trust, identity, certificate
and agent paths must be absolute, so `-C` cannot select a different file.
Repository `core.sshCommand`, `GIT_SSH` and `GIT_SSH_COMMAND` are ignored.

## URL and path rules

| Destination | Path delivered to the remote Git service |
| --- | --- |
| `git@project:team/repo.git` | `team/repo.git`, relative to the remote account |
| `project:/srv/repo.git` | `/srv/repo.git` |
| `ssh://git@example.org:2222/srv/a%20b.git` | `/srv/a b.git` |
| `ssh://git@[::1]/~alice/repo.git` | `~alice/repo.git` |

`git+ssh://` and `ssh+git://` are aliases. URI paths and usernames decode
percent escapes once. The scp-like form preserves literal percent signs.
Use `./a:b` for a local path containing a colon. A colon after a slash
does not select SSH. Put IPv6 literals in brackets.

The client sends a fixed service name and one single-quoted repository
path. It escapes apostrophes and exclamation marks using Git's quoting
convention. It rejects option-like paths, control bytes, malformed escapes
and exec requests longer than 32768 bytes.

## Transfer and failure handling

Discovery and negotiation share the same channel. The client uses Git
protocol v0 and accepts a v1 announcement. It supports SHA-1 repositories,
advertised HEAD symrefs, peeled tags, raw and sideband pack streams,
cloning a shallow source, shallow clone, deepening and partial clone
with lazy object retrieval.
Shallow and filter requests require the corresponding server capabilities.
Advertisements are limited to 64 MiB. Pack bytes stream through the
[Git pack implementation](pack.flex) without that limit.

Incoming data goes to an exclusively created temporary pack. Installation
requires a complete response, a clean channel close, explicit SSH status
zero and a valid pack checksum. Failed clones can leave an initialized
destination. A partial clone may need additional SSH connections at checkout.

Fetch accepts branch names, full ref names, raw SHA-1 IDs and `src:dst`.
For a local branch, use `+src:dst` to allow a non-fast-forward change.
Fetch refuses to write the checked-out branch or make a branch point to a
non-commit. Automatic tag discovery keeps existing local tags. Replacing
one requires a forced refspec such as `+v1:refs/tags/v1`.

Push sends one refspec and a pack produced by the native writer through
a pipe. It supports `HEAD:branch`, `--force`, `+src:dst` and `--delete`.
Supply only a destination name with `--delete`. Unsupported options
including `--dry-run` and `--force-with-lease` fail before connecting.
The client requires `report-status` with `unpack ok` and an exact
`ok <destination>`, then a flush and successful SSH exit. It drains stderr
separately, printing at most 8192 sanitized bytes. If a connection fails
after a push was sent, check `ls-remote` before retrying. The server might
have accepted the update even when the acknowledgement was lost.

## Library and tests

Applications importing `"git"` should call `g_env_init(argc, argv)` once.
The usual `git_ls_remote`, `git_clone_opts`, `git_fetch_opts`, `git_pull`
and `git_push` functions select the transport from the URL.
Applications that only need SSH and local repositories may also put
`extend "git/no-http.flex";` alongside the import.

Run the [test driver](../../tests/git/ssh.py) from the project root
as an unprivileged user with Python 3, Git, `git-shell`, `ssh`, `sshd`,
`ssh-keygen`, `ssh-agent` and `ssh-add` installed.

```sh
python3 -B tests/git/ssh.py build/stage2
python3 -B tests/git/ssh.py --binary build/flexgit-ssh
```

It builds the direct and IR pipelines, runs [offline tests](../../tests/git/ssh.flex),
then uses temporary homes, keys, an agent, loopback-only servers and
disposable repositories. It exercises encrypted keys on a private terminal,
host and user certificates, a jump host and IPv6 when available.
One clone and push fixture forces both connections to rekey during each
transfer. It checks the gateway's classical, uncompressed connection
separately from the destination's P-256 host key, delayed compression
and hybrid key exchange on supporting OpenSSH versions. Stock Git
checks the received bytes, refs, objects and indexes.
A [scripted peer](../../tests/git/ssh_peer.py) also exercises
fragmented packets, failing statuses and blocked writers. Client commands
run with an empty `PATH`. The [SSH runner](../../tests/ssh/run.sh)
checks the static profile on both pipelines and inspects the program
headers when `readelf` is available. The [source checks](proofs/README.md)
target the shared SSH transport helpers. They do not verify the compile-time
extension or the resulting executable.
