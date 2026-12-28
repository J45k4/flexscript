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
| `-F file`, `-F none` | Replace or skip the default `~/.ssh/config`. No system config is merged. |
| `-o name=value` | Apply a [supported directive](config.md). Unknown options and executable directives are errors. |
| `-l user`, `-p port`, `-i file` | Select a username, port or identity. Repeat `-i` to offer more than one file. |
| `-T`, `-t` | Disable or request a PTY. The default requests one for a shell on terminal stdin. A PTY usually merges output streams. |
| `-v` | Report the signed host fingerprint, negotiated directional ciphers and listener ports on stderr. |
| `-J [user@]host[:port]` | Route via one independently verified SSH gateway. Use brackets around a gateway IPv6 address. |

The first assigned scalar wins. Command-line options precede the
destination's username and configuration file. Identities accumulate
in order. `-G` shows the resolved values and effective interaction
policy. The CLI uses `HOME` and `USER`, filling missing values from
the local UID entry in `/etc/passwd`. Before parsing either syntax the
client checks that real and effective IDs match, requires descriptors
0, 1 and 2 to be open, and disables process dumps.

### Trust

The default trust file is `~/.ssh/known_hosts`. For an unknown key
the client shows the host and a SHA-256 fingerprint on `/dev/tty`.
Verify it independently before typing exactly `yes`. The containing
directory must already exist and pass the [file policy](hosts.md).
A changed or revoked key fails without an override. The client also
fails if it cannot record the approved key safely.

`StrictHostKeyChecking=yes` requires existing trust. The other accepted
value is `ask`, the default. `BatchMode=yes` suppresses local prompts,
including on the jump host. It still requires a trusted host and a
usable noninteractive method. Standard input never supplies consent,
a password, a passphrase or a PIN.

### Login

| Selector | Identity and interaction |
| --- | --- |
| `--auth key` | Default. Use OpenSSH Ed25519 key files. Offer the public half first and decrypt an accepted encrypted identity on demand. |
| `--auth key-mfa` | Allow keyboard-interactive continuation after partial success. |
| `--auth password`, `--auth password-mfa` | Read a password on the controlling terminal. Only the latter allows continuation. |
| `--auth keyboard-interactive` | Answer a bounded series of server prompts on the controlling terminal. |
| `--agent socket`, `--auth agent` | Contact the named Unix socket or `SSH_AUTH_SOCK`. Use `-i file.pub` or `IdentityFile` for Ed25519 public keys. With no explicit list, try up to 16 Ed25519 agent identities. |
| `--auth sk`, `--auth sk-mfa` | Use `-i file` for the first OpenSSH security-key identity. `--device /dev/hidrawN` selects a device, otherwise the first available FIDO device is used. `--pin` asks for a PIN. |

With no configured identity the resolver discovers a safe
`~/.ssh/id_ed25519`. Set `IdentityFile none` to suppress discovery.
The private [key policy](keys.md) requires a regular, singly linked
file owned by the current user with mode 0400 or 0600. The CLI reads
private files only after host verification. It signs after an exact
public-key acceptance reply and tries another key after an ordinary
refusal only if the server still offers public-key login. A failed
signature, wrong passphrase or malformed reply stops login. No automatic
password fallback, agent forwarding or hardware-key enrollment occurs.
In agent mode, missing or unusable public files are skipped within the
explicit list. An empty explicit list disables login with that agent.
Config display and control clients never need a fresh login or an agent.
See the [MFA](mfa.md), [security-key](sk.md) and [agent](agent.md) limits.

### One jump host and idle checks

```sshconfig
Host gateway
    HostName bastion.example.org
    User gateway-user
    IdentityFile ~/.ssh/gateway_ed25519

Host work
    HostName internal.example.org
    User alice
    IdentityFile ~/.ssh/work_ed25519
    ProxyJump gateway
    ServerAliveInterval 30
    ServerAliveCountMax 3
```

`flexssh work` first authenticates to the gateway with its own configured
Ed25519 file. The destination username, identity, port and trust override
stay local to that destination. Both aliases use the file selected by
`-F`. Configure each host's trust in that file or the default trust store.
The gateway must permit TCP forwarding to the destination. Nested jumps
and using a shared master as the gateway are unsupported. The destination
gets a separate SSH exchange, host check and login inside the tunnel.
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

`-N` without `-M` needs at least one listener. It runs in the foreground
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

The foreground master owns the verified session. The socket must be in
a private directory owned by the current UID, typically mode 0700. Every
process with that UID can potentially run commands under the master's
login. A client must match the resolved host, port and username.
`-O stop` and `-O exit` stop accepting commands and let existing commands
drain. A configured `ControlPath` or `-S` selects the local protocol.
Failure never launches or repeats a command over a new connection.
Use `-S none` for an independent connection. The [sharing protocol](control.md)
supports commands with independent stdin, stdout, stderr and status.
Shell, PTY, transfer and forwarding clients require their own connections.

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
