# Codex backend for the agent loop

The native Linux x86-64 backend connects to the ChatGPT Codex Responses
endpoint at `chatgpt.com/backend-api/codex/responses`. It uses OpenSSL 3
with system trust and checks the peer's name. It never follows redirects.
The [base agent loop](../README.md) remains usable offline and in the VM.

Choose one import for the entire program. Both include the agent API.

| Import | JSON representation |
| --- | --- |
| `agent/codex` | SDK tree |
| `agent/codex/host.flex` | SDK host vectors with a recoverable provider reader |

## Try a prompt

The [native example](../examples/codex.flex) accepts an explicit ChatGPT
login cache and a model available to that account. Running the binary sends
the prompt to Codex and can consume account quota.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
flexscript libs/agent/examples/codex.flex -o /tmp/codex-chat
/tmp/codex-chat "$HOME/.codex/auth.json" auto "$MODEL" 'What is 6 times 7?'
```

| Mode | Behavior |
| --- | --- |
| `websocket` | Use WSS with the Codex response.create protocol. Reuse a clean connection during the run, including across tool calls. |
| `http` | Use HTTPS POST with streaming server-sent events. A completed JSON response is also accepted. |
| `auto` | Try WSS. An upgrade refusal with HTTP 404, 405 or 426 selects HTTPS for the rest of that run. |

An invalid upgrade, failed certificate check, authentication failure, rate
limit or broken stream ends the attempt. The client never resends a model
request automatically after a write may have begun. Both transports send the
full input with store disabled, including encrypted reasoning from earlier
turns. A socket is retired after 45 seconds idle, on unread data between
requests, on a change of run or credentials, and after cancellation or error.

## Drive a turn

```flexscript
import "agent/codex";

fn begin(c,run_id,room,model,prompt) {
    let o=codex_options(c,run_id,room,model);
    if !o {return 0;}
    agj_put(o,"instructions","Answer concisely.");
    return agent_start(o,agent_input(prompt));
}

fn submit(c,s,cmd) {
    if codex_busy(c) {return "Codex request already active.";}
    if !codex_start(c,s,cmd) {return codex_error(c);}
    if codex_wait(c,s)<0 {return codex_error(c);}
    return 0;
}
```

Create one client per active run using `codex_from_file(path,mode)`,
`codex_from_auth(cache,mode)` for a decoded cache or
`codex_client(access_token,account_id,mode)` for an application-managed login.
Zero means the login, mode or allocation was invalid. The cache must be
a regular file up to 64 KiB with `tokens.access_token` and `tokens.account_id`.
The optional `auth_mode` must be `chatgpt` or null. Both credential fields are
nonempty visible ASCII, up to 7680 bytes for a token and 256 for the account.
The host owns authorization, renewal and secure storage. Use
`codex_replace_token(c,token,account_id)` while idle to renew the same account.
It returns 1 on success. Use a fresh client and authorized history for another
account. Call `codex_free(c)` on every exit path.

`codex_options` creates Responses options and prefixes the host's scope with
an account fingerprint. Use a fresh run ID and a scope that identifies the
conversation and assistant. Run ID and model are printable ASCII identifiers
up to 256 bytes. Scope is nonblank and up to 4025 bytes before prefixing.
Credentials stay out of commands and saved state. Treat the state as private.

1. Call `agent_next(s)` and persist its state transition before dispatch
   if the operation must survive a restart.
2. For a fresh model or compact command, call `codex_start(c,s,cmd)`.
   It returns 1 on success. A pending ticket, stale sequence, mismatched
   account or busy client returns 0. Check `codex_busy(c)` before starting
   a second operation. Busy rejection leaves the active request unchanged.
   Project attachments or add reasoning effort to the command's request
   before submission. The client makes its own copy.
3. Call `codex_wait(c,s)` in a CLI or repeatedly call `codex_step(c,s)` in a
   scheduler. Pass the same active state or its matching restored checkpoint.
   The client owns its transport buffers across arena resets.
4. After a successful completion, call `agent_next(s)` again. The host checks
   permissions, validates tool arguments and supplies `agent_result`.
   Only a validated completed response can make a tool runnable.

| Step result | Meaning |
| --- | --- |
| 0 | Pending. Yield to the scheduler. |
| 1 | Preview available. `codex_delta_kind(c)` returns text, refusal or summary. Copy `codex_delta_text(c)` before the next poll. |
| 2 | Applied to the loop via `agent_reply`. Check the next command. |
| -1 | Stopped. Inspect the error and decide how to resolve the outstanding effect. |

`codex_wait` skips previews and returns 2 or -1. A custom decoder can instead
call `codex_poll(c)` until it returns 1, decode `codex_data(c)` with a
recoverable parser, then call `codex_accept(c,s,event)` exactly once. Pass zero
on parse failure. The poll returns 0 while pending and -1 on failure. Raw data
can contain private model items and must stay out of logs and UI previews.

## Failures and cancellation

`codex_problem(c)` gives a category and `codex_error(c)` a public diagnostic.
The client omits provider error bodies from diagnostics. `codex_status(c)`
reports the HTTP or upgrade status when known, `codex_transport(c)` the
selected transport, and `codex_dispatched(c)` whether model bytes might have
left the process. Inspect them before starting another operation.

- On a context error, use `agent_compact(s,cmd)` if the loop permits it.
- On auth, forbidden or rate_limit errors, resolve the account or quota
  issue before retrying. For other errors, inspect the diagnostic.
- On transport, timeout or incomplete errors, the provider may have run the
  request. Use `agent_fail` and `agent_retry` only for an intentional retry.
  On protocol, stale or request errors, check the command and checkpoint.
- `codex_cancel(c)` aborts active I/O and returns 1, or 0 if idle. Also call
  `agent_cancel(s,reason)` to end the run. Cancellation cannot recall work
  the provider has received.

The default request deadline is 240 seconds including fallback. Configure
`codex_timeout(c,ms)` while idle with 1 to 3,600,000 milliseconds. The request
limit is 8 MiB including the WebSocket envelope. Each event is limited to
2 MiB and the response stream to 8 MiB. The [HTTP client](../../http/README.md)
uses an owned DNS helper. The calling thread drives socket and TLS I/O.

## Offline verification

Run `FLEX_COMPILER=build/stage2 python3 scripts/test-agent-codex.py` from
the checkout. The tests generate a local TLS certificate, use synthetic
credentials, and exercise both native compiler pipelines and both JSON
representations. They do not read a user login or contact Codex.
