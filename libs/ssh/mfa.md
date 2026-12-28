# Passwords and keyboard-interactive SSH login

Import `"ssh/mfa.flex"` for the native client or `"ssh/prompt.flex"` for
the terminal reader alone. These experimental Linux APIs use the existing
[SSH transport](README.md) and [terminal helpers](terminal.flex).

**Verify the host first.** Use `ssh_connect_known` or `ssh_connect_pinned`,
or finish `ssh_verify_host` or `ssh_verify_key` on an existing connection.
Only then collect credentials. The authentication calls check trust before
loading a key, reading a password or opening prompts. A standalone call
to `ssh_read_secret` has no session and cannot make that decision for you.

## Select one login flow

| Call | First method | If the server requires another factor |
| --- | --- | --- |
| `ssh_auth_key_mfa(s,user,key,pass,pass_n)` | Sign with an [Ed25519, ECDSA P-256 or RSA SHA-2 key](identity.md) | Hidden keyboard-interactive prompts |
| `ssh_auth_password_mfa_tty(s,user)` | Read a hidden password | Hidden keyboard-interactive prompts |
| `ssh_auth_password_mfa(s,user,password,n)` | Send the supplied password bytes | Hidden keyboard-interactive prompts |
| `ssh_auth_interactive(s,user)` | Start keyboard-interactive directly | Continue the same exchange across rounds |
| `ssh_auth_password_tty(s,user)` | Read a hidden password | Fail |
| `ssh_auth_password(s,user,password,n)` | Send the supplied password bytes | Fail |

Use the direct interactive call when the server asks for both the
password and the verification code through PAM. Use the password MFA
call when the server expects the separate RFC 4252 password method first.
The key's `pass,pass_n` unlock the local key file. Use `0,0` for a plain key.
A supplied login password is a counted byte string of up to 4096 bytes.
An explicit empty password is allowed. Keep credentials out of argv and
logs. Wipe all caller-owned secrets with `crypto_wipe` after use.

Every login call returns 1 for a final server success and 0 on failure.
An MFA call accepts an immediate success if the server allows it. **The
server enforces the number and type of factors.** A partial success
continues only when the server names `keyboard-interactive` in a valid
method list. The client keeps the same SSH service and connection. A
challenge with no prompts gets an empty response, so a push approval can
complete without a code. A partial reply never enables channels.

The raw key, seed and agent calls stay noninteractive. An unsigned RSA
offer can negotiate either SHA-2 hash before the client signs. Rejection
of a signed request, a password-change request, a malformed
reply, cancellation or a timeout ends the attempted exchange. Close the
session with `ssh_close` on either outcome when finished with it.
`ssh_authenticated_user(s)` returns a borrowed NUL-terminated copy of
the username sent by a successfully authenticated client, valid until
close, or 0 for other sessions. Treat the returned bytes as read-only.

## App-managed prompts

These synchronous calls take two additional caller-owned descriptors.

- `ssh_auth_interactive_fd(s,user,input,output)`
- `ssh_auth_key_mfa_fd(s,user,key,pass,pass_n,input,output)`
- `ssh_auth_password_mfa_fd(s,user,password,n,input,output)`

Use private pipes or a private duplex stream. Keep both descriptors
separate from the SSH socket, including any duplicates. The application
must service prompts while the call is running. Serialize access to the
session and the open file descriptions. The library temporarily enables
nonblocking mode for individual I/O calls and leaves both descriptors open.

For each round the library writes LF-terminated records to `output` in
this order. The first two records are omitted when their text is empty.

| Record | Meaning |
| --- | --- |
| `name TEXT` | Server-supplied challenge name |
| `instruction TEXT` | Server-supplied instructions |
| `prompts N` | Number of answers for this round, 0 through 8 |
| `prompt 0 TEXT` or `prompt 1 TEXT` | One prompt and its server echo flag |

Preserve spaces in the text, including an empty prompt after the last
separator. For each prompt, send exactly one line to `input` before
waiting for the next prompt. Use LF or CRLF and up to 4096 answer bytes.
An empty line submits an empty answer. EOF before a terminator, ASCII
control bytes in the answer, DEL or an overlong line cancel the exchange.
Send nothing for `prompts 0`. Treat every answer as sensitive, even
when the server asks for echo. A terminal input descriptor always has
echo disabled. Use the call's return value to determine login success.

## Hidden terminal input

`ssh_read_secret(prompt,out,cap,timeout_ms)` opens the controlling
`/dev/tty` for a hidden PIN or other local secret. Redirected standard
input is never a fallback. Pass a NUL-terminated prompt up to 1024 bytes,
a separate writable buffer of 1–4096 bytes and a timeout of
1–2147483647 milliseconds. The result is a byte count from 0 to `cap`
without a terminator, or −1 on failure. After a read attempt fails, the
library clears the destination. Check the result before using any bytes.

Enter submits the line. Backspace erases a character and Ctrl-U clears
the line. Ctrl-C, Ctrl-D, Ctrl-Z and Escape cancel. The reader disables
echo before prompting, discards pending terminal input on entry and
exit, then restores the saved mode before restoring the signal mask.
While prompting, a private signal descriptor handles HUP, INT, QUIT,
PIPE, TERM, TSTP, TTIN and TTOU. Signals the caller already blocked stay
blocked. Run in the foreground on one thread or block these signals in
the other threads. A process crash or uncatchable kill can prevent cleanup.

## Bounds and verification

The connection timeout gives the entire login one monotonic deadline,
including local I/O, additional rounds and push waits. Choose enough
time for the user to respond. Scheduling, local files and computation
can delay return. The client permits 16 rounds, eight prompts per round
and 15 banners before a reply. Names, instructions, language tags and
individual prompts are limited to 256, 4096, 64 and 1024 bytes respectively.
It validates each request before showing text or reading any response.
Displayed bytes outside printable ASCII become `?`, including control
sequences and non-ASCII text. Banners and language tags are suppressed.
The library clears owned password and answer buffers and packet staging
storage. Physical erasure, system I/O and server policy remain outside
the [source checks](proofs/mfa.flex).

The [native tests](tests/mfa.flex) and [Python fixture](../../tests/ssh/mfa.py)
use synthetic identities, local socketpairs, pipes and disposable PTYs.
They need no SSH daemon, user account, service configuration or hardware key.
Run from the repository root.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build/fido-mfa
for pipeline in direct ir; do
    build/stage2 --native-pipeline "$pipeline" libs/ssh/tests/mfa.flex -o "build/fido-mfa/mfa-$pipeline"
    PATH='' "build/fido-mfa/mfa-$pipeline"
done
python3 tests/ssh/mfa.py build/stage2
build/stage2 verify libs/ssh/proofs/mfa.flex --no-trusted --defer-memory-aliases \
    --circuit-gates=524287 --circuit-words=131072
```
