# SSH terminal and command execution

Import `"ssh"` or `"ssh/terminal.flex"`. Pass an authenticated client
connection with no selected channel. Each call opens one session, handles its
I/O and closes the channel. The caller owns the connection and eventually
calls `ssh_close(s)`. The implementation uses Linux system calls and the
[channel API](channels.md). For ARM64 use the [cross-builder](arm64.md).

| Call | Behavior |
| --- | --- |
| `ssh_shell(s,term)` | Request a remote PTY and interactive shell. A null or empty terminal name selects `xterm-256color`. |
| `ssh_exec(s,command)` | Request a command without a PTY. Connect stdin, stdout and stderr to the remote process. |
| `ssh_terminal(s,command,term,tunnels)` | Pass a null command for a shell and a null terminal name to disable the PTY. Pass 0 or a [tunnel set](tunnels.md) on the same connection. |
| `ssh_exec_capture(s,command,out,capacity,err,err_capacity,counts)` | Send EOF immediately and capture stdout and stderr in separate binary buffers. |

All four return the remote exit status, including a nonzero status, or
`-1` on failure or missing status. A remote exit signal supplies no numeric
status. Commands and terminal names are NUL-terminated. The server decides
how to interpret the command string. Avoid interpolating untrusted text.

## Streaming

Use the streaming calls in a foreground process with descriptors 0, 1 and
2 open and reserved for the call. Keep the SSH socket separate. The client
reserves its signal descriptor before requesting a process. Ordinary
channel data goes to stdout and extended stderr data to stderr. A remote
PTY generally merges both at the server. Remote bytes reach the terminal
unchanged, including escape sequences.

The loop polls stdin, the SSH socket, output descriptors with queued bytes,
a private signal descriptor and any supplied forwarding endpoints. The
caller owns the tunnel set and must free it after the call. The loop
services configured keepalives while waiting. It buffers at most one 32 KiB
chunk of stdin and two 32 KiB chunks of output in addition to the channel's own
receive window. It sends stdin only with channel credit and a writable
socket. Short local writes preserve the unconsumed suffix. A stalled stream
can delay later output when both slots fill. The loop continues processing
channel control messages. Each local read or write temporarily enables
`O_NONBLOCK` if needed and restores the original file status flags.

Local EOF sends SSH EOF after buffered input. The client continues draining
output. Remote EOF alone still allows input until exit or close. After
both EOFs and output drain, the loop keeps servicing tunnels and keepalives
until CLOSE under one session timeout. It can still receive exit status
during that wait. An otherwise idle session can wait indefinitely.

## Terminal and signals

When a PTY is requested, the client saves the Linux terminal attributes on stdin, enables raw
eight-bit input and disables echo, local signal generation and output
translation. Control keys such as Ctrl-C and Ctrl-Z travel to the remote
PTY. Redirected input skips the local mode change. The client reads window
dimensions from stdin or stdout, using 80 columns and 24 rows for missing
dimensions. It sends changed dimensions on SIGWINCH and checks for changes
every 500 ms while idle even without a controlling terminal.

During streaming, HUP, INT, QUIT, PIPE, TERM, TSTP, TTIN and TTOU abort the
call with `-1`. A private `signalfd` receives only signals newly blocked
by the calling thread. No process-wide handler is replaced. Use a single
thread or keep the same signals blocked on other threads. Cleanup restores
the terminal before restoring the original signal mask and completing
any remaining teardown. Signal handling may wait for channel setup or a synchronous
packet operation.
An uncatchable kill or abnormal process crash can prevent restoration.

## Capture

Supply disjoint writable buffers and a 16-byte `counts` area separate from
the command and session. A zero capacity permits a null buffer. The first
word is the stdout byte count and the second is stderr. Embedded NULs are
preserved. No terminator is appended. An exact fit succeeds. On overflow
the call retains the prefix that fit, closes the channel and returns `-1`.
The counts describe the stored bytes, which may be partial on failure.
An invalid buffer layout is rejected before either count is written.

```flex
fn check_reply(s) {
    let p=cr_alloc(48);
    if !p {return 0;}
    let status=ssh_exec_capture(s,"printf ok",p+16,16,p+32,16,p);
    let ok=status==0 && load64(p)==2 && !load64(p+8)
        && crypto_equal(p+16,"ok",2);
    cr_free(p,48);
    return ok;
}
```

## Offline checks

Run from the repository root with a current compiler. The [native tests](tests/terminal.flex)
use a private PTY, pipes and signals sent only to the test process.
The [contracts](proofs/terminal.flex) check the production capture bounds
and selected exact copies, terminal flags, signal mask, dimensions, poll
selection and slot accounting. Kernel behavior, the SSH peer and progress
of the full I/O loop remain outside these proofs.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
mkdir -p build/ssh/terminal
for pipeline in ir direct; do
    "$compiler" --native-pipeline "$pipeline" libs/ssh/tests/terminal.flex -o "build/ssh/terminal/test-$pipeline"
    PATH='' "build/ssh/terminal/test-$pipeline"
done
"$compiler" verify libs/ssh/proofs/terminal.flex --no-trusted --defer-memory-aliases
```
