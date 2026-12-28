# flexssh

Build the [native Linux client](README.md#start-with-flexssh) directly
on x86-64 or use the [ARM64 builder](arm64.md). The executable runs on
its own. No local shell, SSH program or shared library participates in
a connection. An explicitly selected agent or hardware key is optional.
For a separate checked transport process use [flexssh-sandbox](sandbox.md).

## Connect

```sh
flexssh -G work
flexssh alice@host
flexssh -p 2222 -i ~/.ssh/id_ed25519 alice@host uname -a
flexssh -F none -oBatchMode=yes -oUserKnownHostsFile=/private/known \
    -i /private/key alice@host 'printf hello'
```

Local options come **before** the destination. A lone `--` ends option
processing. The destination is `[user@]host`, an IPv4 or IPv6 address, or
an alias. Everything after it is joined with single spaces into one remote
command of up to 32768 bytes. The server interprets that text, typically
with a shell. Quote for the remote shell and keep untrusted input out of
command text. For binary data use stdin or SFTP. With no command the
client requests a shell. Use a leading `--` to disambiguate commands
that resemble the [original positional form](#exit-status-and-original-syntax).

| Option | Behavior |
| --- | --- |
| `-h`, `--help`, `-V`, `--version` | Print usage or version when used alone. |
| `-G` | Print the effective destination configuration without connecting, reading private key contents or prompting. |
| `-F file`, `-F none` | Replace or skip both default files. Without `-F` the resolver reads `~/.ssh/config` and then `/etc/ssh/ssh_config`. |
| `-o name=value` | Apply a [supported directive](config.md). Unknown options and executable directives are errors. |
| `-l user`, `-p port`, `-i file` | Select a username, port or identity. Repeat `-i` to offer more than one file. |
| `-T`, `-t` | Disable or request a PTY. The default requests one for a shell on terminal stdin. A PTY usually merges output streams. |
| `-v` | Report the signed host fingerprint, key exchange, directional ciphers, compression and listener ports on stderr. |
| `-C` | Request [delayed compression](compress.md). The peer can decline it. |
| `-J [user@]host[:port][,hop...]` | Use up to eight independently verified gateways. Put brackets around IPv6 addresses. |

The first assigned scalar wins. Command-line options precede the
destination's username and configuration file. Identities accumulate
in order. `-G` shows the resolved values and effective interaction
policy. The CLI uses `HOME` and `USER`, filling missing values from
the local UID entry in `/etc/passwd`. Before parsing either syntax the
client checks that real and effective IDs match, requires descriptors
0, 1 and 2 to be open, and disables process dumps.

The [configuration reference](config.md) describes `Include`, `Match`,
ordered identities, timeouts, path tokens and safe proxy forms. Use
`-oKexAlgorithms=mlkem768x25519-sha256` to require [hybrid exchange](hybrid.md)
on a fresh connection. By default X25519 alone is also allowed.
`Compression yes` or `-C` can reduce repetitive transfers but may reveal
information through lengths when sensitive and untrusted data share a
stream. The default is off.

### Trust

The default trust file is `~/.ssh/known_hosts`. For an unknown key
the client shows the host and a SHA-256 fingerprint on `/dev/tty`.
Verify it independently before typing exactly `yes`. The containing
directory must already exist and pass the [file policy](hosts.md).
A changed or revoked key fails without an override. The client also
fails if it cannot record the approved key safely.

OpenSSH host certificates require a preconfigured `@cert-authority`
record, the correct host principal and a valid time window. They cannot
be approved through the first-use prompt. The SHA-256 fingerprint is
for the subject key. The server must sign with the negotiated algorithm.

`StrictHostKeyChecking=yes` requires existing trust. The other accepted
value is `ask`, the default. `BatchMode=yes` suppresses local prompts,
including on the jump host. It still requires a trusted host and a
usable noninteractive method. Standard input never supplies consent,
a password, a passphrase or a PIN.

### Login

| Selector | Identity and interaction |
| --- | --- |
| `--auth key` | Default without a selected agent. Use OpenSSH Ed25519, ECDSA P-256 or RSA key files. Offer the public half first and decrypt an accepted encrypted identity on demand. |
| `--auth key-mfa` | Allow keyboard-interactive continuation after partial success. |
| `--auth password`, `--auth password-mfa` | Read a password on the controlling terminal. Only the latter allows continuation. |
| `--auth keyboard-interactive` | Answer a bounded series of server prompts on the controlling terminal. |
| `--agent socket`, `--auth agent` | Use a selected local agent. An explicit `-i file.pub` or `IdentityFile` restricts offers to public files. Without a restriction, try up to 16 supported agent identities. |
| `--auth sk`, `--auth sk-mfa` | Use `-i file` for the first OpenSSH security-key identity. `--device /dev/hidrawN` selects a device, otherwise the first available FIDO device is used. `--pin` asks for a PIN. |

With no configured identity the resolver checks `~/.ssh/id_ed25519`,
`~/.ssh/id_ecdsa` and `~/.ssh/id_rsa` in order. Set `IdentityFile none`
to suppress discovery. For each file, try matching `CertificateFile`
entries or the automatic `-cert.pub` sibling before the ordinary key.
`CertificateFile none` suppresses sibling discovery.
The private [key policy](keys.md) requires a regular, singly linked
file owned by the current user with mode 0400 or 0600. The CLI reads
private files only after host verification. It signs after an exact
public-key acceptance reply and tries another key after an ordinary
refusal only if the server still offers public-key login. A failed
signature, wrong passphrase or malformed reply stops login. No automatic
password fallback, agent forwarding or hardware-key enrollment occurs.
In agent mode, missing or unusable public files are skipped within the
explicit list. An empty explicit list disables login with that agent.
`IdentityAgent` selects a configured socket or the literal `SSH_AUTH_SOCK`
unless an explicit authentication mode overrides that selection.
`IdentityAgent none` disables the configured agent. An explicit
`--agent` supplies its own socket. With `IdentitiesOnly yes` and no
explicit list, use the public siblings of discovered private identities.
Config display and control clients never need a fresh login or an agent.
See the [identity](identity.md), [MFA](mfa.md), [security-key](sk.md)
and [agent](agent.md) limits.

### Jump hosts and idle checks

```sshconfig
Host edge
    HostName edge.example.org
    User edge-user
    IdentityFile ~/.ssh/edge_ed25519

Host gateway
    HostName bastion.example.org
    User gateway-user
    IdentityFile ~/.ssh/gateway_ed25519

Host work
    HostName internal.example.org
    User alice
    IdentityFile ~/.ssh/work_ed25519
    ProxyJump edge,gateway
    ServerAliveInterval 30
    ServerAliveCountMax 3
```

`flexssh work` authenticates to edge, gateway and work in that order.
The destination username, identity, port and trust override stay local
to that destination. All aliases use the files selected by `-F`. Configure
each host's trust separately. A gateway needs to allow TCP forwarding
only to the following endpoint. A gateway can also specify its own
`ProxyJump`. Repeated resolved host and port pairs and routes over eight
gateways fail during resolution. Each gateway uses its own file identity
or configured local agent. Sharing applies to the destination connection.
[Keepalives](channels.md) are disabled by default and configured per hop.

## Forwarding

```sh
flexssh -N -L 18080:127.0.0.1:8080 -D 1080 work
flexssh -N -R 0:127.0.0.1:8000 work
flexssh -L 18080:127.0.0.1:8080 work 'sleep 60'
```

`-L` listens on the client and reaches a service from the server.
`-R` listens on the server and reaches a service from the client.
`-D` provides a local SOCKS5 CONNECT proxy. Each listener binds to
IPv4 loopback. An optional `127.0.0.1:` or `localhost:` prefix is accepted.
Enclose IPv6 targets in brackets. Port 0 selects a free listener port
and prints it on stderr. A target port must be nonzero.

`-N` without a configured master needs at least one listener. It runs in the foreground
until interrupted. Omit `-N` to run the listeners alongside a shell or
command for that session's lifetime. Any process able to reach a listener
can use it. Limit access and server forwarding permissions. See the
[tunnel limits](tunnels.md) and [one-shot alternative](forward.md).

## Connection sharing

```sh
flexssh -M -S ~/.ssh/work.sock -N work
# In another terminal
flexssh -S ~/.ssh/work.sock -O check work
flexssh -S ~/.ssh/work.sock work uname -a
flexssh -S ~/.ssh/work.sock -O exit work
```

The master owns the verified session. The socket must be in
a private directory owned by the current UID, typically mode 0700. Every
process with that UID can potentially run commands under the master's
login. A client must match the resolved host, port and username.
`-O stop` and `-O exit` stop accepting commands and let existing commands
drain. A configured `ControlPath` or `-S` selects the local protocol.
Failure never launches or repeats a command over a new connection.
Use `-S none` for an independent connection. The [sharing protocol](control.md)
supports commands, shells, PTY resize, SFTP and forwarding. Existing
masters keep the login, route, host trust and transport policy established
at creation. Choose distinct paths for profiles with different trust
requirements even when they resolve to the same host, port and user.

To share a connection automatically and retire it after five idle minutes,
configure a private socket path and an idle timeout.

```sshconfig
Host work
    ControlMaster auto
    ControlPath ~/.ssh/flex-%C
    ControlPersist 5m
```

`auto` starts a master only when the socket name is definitely absent.
A stale socket, an unsafe directory or a mismatched user fails closed.
With only a path, the default `ControlMaster no` requires an existing
master. `-M` or `ControlMaster yes` requests a new one. An explicit
`-MN` runs in the foreground unless persistence is enabled. A master
started for an action with `ControlPersist no` retires when its clients
finish. Use `ControlPersist yes` for indefinite sharing until stopped.
The local protocol is specific to Flexscript. Give it a different path
from OpenSSH control sockets.

## Transfer files

```sh
flexssh --put --pipeline 8 work ./report.bin reports/report.bin
flexssh --get --resume work reports/report.bin ./report.bin
flexssh --get -r --resume --pipeline 16 work assets ./assets
```

Use exactly two paths after the host. The destination is the exact
target path. `-r` or `--recursive` enables trees. `--pipeline` accepts
1–16 outstanding requests, default 8. New transfers avoid replacement.
`--resume` checks the existing prefix before continuing. Transfers can
leave partial files or previously completed tree entries on failure.
See [SFTP](sftp.md) for staging, file types and concurrent changes.

## Exit status and original syntax

The client returns a remote status in 0–255, 0 for other successful
operations, 2 for usage or configuration errors, and 255 for connection,
login or operation failures and missing or out-of-range remote status.
Diagnostics go to stderr. Remote status 255 can also indicate normal
command completion.

The original noninteractive form is retained for existing scripts.

```text
flexssh HOST PORT KNOWN_HOSTS USER IDENTITY ACTION

IDENTITY   key FILE
           protected FILE
           agent SOCKET PUBLIC_KEY

ACTION     exec COMMAND
           shell [TERM]
           get REMOTE LOCAL
           put LOCAL REMOTE
           forward LOCAL_PORT TARGET PORT
```

This form uses explicit trust and identities, with no config lookup.
With no leading options, the client reserves a decimal port in the
second position or `key`, `protected` or `agent` in the fifth position
for this syntax. It rejects malformed forms before connecting. For
example, use `flexssh -- work printf %s my key` to send those words
as a command.
Supply one command argument. `protected` reads up to 1024 passphrase bytes
from an inherited private pipe on descriptor 3 through LF or EOF. The
one-shot `forward` prints its local port to stdout. Old `get` and `put`
require new files. A leading `--` always selects the new destination form.
