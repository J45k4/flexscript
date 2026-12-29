# Agent loop

`import "agent";` gives a Flexscript host a resumable loop for OpenAI
Responses and Chat Completions. Each call to `agent_next` returns one command.
The host supplies the model reply or tool result and asks for the next command.
There is no polling interval, socket, database, clock or executor inside the loop.

For a ChatGPT Codex account, use [`import "agent/codex";`](codex/README.md)
or `agent/codex/host.flex`. The optional native backend handles verified
WebSockets, HTTPS streaming, cancellation and account-bound request delivery.

Try the [offline example](examples/offline.flex) from the SDK checkout.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
flexscript run --restricted libs/agent/examples/offline.flex
# The product is 42
```

The [local client](examples/local-chat.flex) uses the SDK HTTP client and
a read-only UTF-8 byte counter. With a tool-capable Chat Completions server on
localhost, pass its port, model name and a prompt.

```sh
flexscript libs/agent/examples/local-chat.flex -o /tmp/local-chat
/tmp/local-chat 8080 my-model 'Use byte_count to count the UTF-8 bytes in 猫.'
```

## Starting a run

```flexscript
import "agent";

fn begin() {
    let o=agent_options("run-17","room-4/bot-2/account-8","responses","my-model");
    j_add(o,"instructions",j_text("Use the available tools when useful."));
    j_add(o,"max_rounds",j_number(16));
    let error=agent_custom(o,"flexscript","One complete Flexscript program.");
    if error {m_print(2,error);return 0;}
    return agent_start(o,agent_input("Calculate 6 times 7."));
}
```

Choose one JSON implementation for the whole program.

| Import | Values | Persistence |
| --- | --- | --- |
| `agent` | [SDK JSON tree](../json/README.md), as used by Biscuit | `j_encode` and `j_parse` |
| `agent/host.flex` | [Host JSON vectors](../../scripts/lib/json.flex), as used by Collie | `j_dump` and a host parser |

Both entry points run the same code. The host JSON reader accepts integer
numbers and asserts on malformed input. Use a recoverable parser for untrusted
provider bytes and one that preserves fractional metadata. The event API
takes decoded JSON nodes. Strings passed as arguments are zero-terminated.
`agent_text(node,key)` and `agent_number(node,key)` return an empty string or
zero for missing or mistyped fields.

`agent_options(run_id,scope,protocol,model)` returns an options object.
Use a fresh printable ASCII run ID of up to 256 bytes. Scope is a nonempty,
nonsecret identity chosen by the host. Include the conversation, assistant,
provider account and any other boundary for reuse of private model history.
Use `"responses"` or `"chat"` for the protocol. Keep credentials outside
options and state.

| Optional field | Default | Meaning |
| --- | --- | --- |
| `instructions` | Empty | Responses instructions or a Chat system prefix |
| `tools` | Empty | Array of provider-native tool definitions |
| `max_calls` | 1 | Up to 64 calls per reply, dispatched serially |
| `max_rounds` | 16 | Accepted model replies per run, with 0 for no round cap |
| `compact_at` | 0 | Estimated token threshold for Responses compaction, disabled at 0 |
| `retain_bytes` | 64000 | Byte budget for complete recent user messages kept beside a checkpoint |

Use `agent_function(options,name,description,parameters)` for a JSON Schema
function on either protocol. It selects the appropriate provider envelope.
`agent_custom(options,name,description)` registers a raw text tool on Responses.
Both return zero on success or an error string. Finish configuring the options
before starting the run. Requests set `parallel_tool_calls` to false, as both
reference hosts do. The `max_calls` limit controls how many calls the loop
accepts if a provider returns a batch.

`agent_start(options,history)` copies its arguments and returns a state object
or zero. `agent_options_error(options)` diagnoses configuration errors.
`agent_input(text)` makes a one-message array. To seed a longer history,
use an array of provider-native items, including ordered, completed tool pairs.
`agent_message(role,text)` makes a text message. Only seed histories the host
has authorized for this identity.

## Driving the loop

Call `agent_next(state)` after each accepted event. Use the returned command
as the ticket for the corresponding completion. **Commit the changed state
before dispatching the command** if the operation must survive a restart.
A second call while the effect is outstanding returns a ticket without work.
If the host already builds provider requests, use `agent_claim(state)` in
place of `agent_next`. It performs the same transition and omits the model
or compaction request copy. Tool commands still include their input.

| Command `kind` | Host action |
| --- | --- |
| `model` | Send `request` to the chosen provider. Pass the decoded completion to `agent_reply(state,command,reply)`. |
| `tool` | Authorize and validate `name`, `type`, `call_id` and `input`. Pass the actual output string to `agent_result(state,command,text)`. |
| `compact` | Send the supplied Responses request with its `compaction_trigger`. Use `agent_reply` with the completed checkpoint response. |
| `pending` | Wait for the outstanding `operation` or look up its receipt. You can use this ticket to deliver the matching result. |
| `uncertain` | The tool may have run. Recover its result from a trusted source or cancel. |
| `limit` | Stop or explicitly add rounds with `agent_extend(state,extra)`. The completed tool results stay in context. |
| `failed` | Inspect `error`. Use `agent_retry(state)` for an explicit new model or compaction attempt. |
| `cancelled` | Stop. Discard late completions. |
| `done` | Display `answer`. |

For a `function` tool, `input` is the provider's JSON argument **string**.
Parse it and validate against the tool's requirements before execution.
For a `custom` tool, `input` is raw text, including a possible empty string.
Validate it before execution. A known tool failure, including a
permission denial, can be returned as ordinary tool output. For structured
output, encode a JSON value to text first.

Event handlers return zero on success or an error string on rejection.
A rejected reply leaves the current effect outstanding. Ignore stale events.
Use `agent_fail(state,command,reason)` for an unsuccessful model request or
an unknown tool outcome. Only model and compaction failures permit explicit
retry. Retrying a model request can incur another provider charge.
`agent_cancel(state,reason)` stops further dispatch. The host remains
responsible for interrupting or reconciling any external work.

The host owns live authorization and usage accounting. For custom providers
it also handles HTTP, WebSocket and SSE framing, deadlines and authentication.
Send only `command.request` to the provider. The host may add transport fields
or resolve attachment references on that copy. Stream previews separately
and feed only a completed response
or a `response.completed` event to `agent_reply`. Chat accepts a single
completed choice. A Responses commentary-only reply produces `state.progress`
and continues the loop. A final message or refusal produces `answer`.
Tool calls take precedence over prose.

An adapter that already verified the streaming output can supply a completed
Responses envelope with flattened assistant items using `role`, string
`content` and optional `phase`. Keep tool and reasoning items typed. A host
with its own retention policy can call `agent_compact_result(state,command,history)`
with retained user messages followed by one encrypted checkpoint. Only use
this path for history assembled by the host from verified provider output.

## Checkpoints and history

- Serialize the state as JSON in trusted storage. Treat it as private. It
  contains provider items, instructions, tool inputs and results. The host
  owns storage limits and the JSON arena lifetime. Save before resetting an
  arena and restore into a fresh arena for long-running services.
- `agent_restore(options,decoded_state)` validates the version, original
  settings, history, pending batch and call IDs. It returns the supplied node
  or zero. The host must serialize writers to each run and recheck grants.
  Use `scope`, `run_id`, `seq` and the tool's `call_id` for durable receipt
  lookup. The library cannot atomically commit an external side effect.
- A batch is validated in full before dispatch. Provider items and ordered
  outputs enter `state.history` together when the last result arrives. A
  suspended VM can checkpoint and resume within a single pending tool call.
  Keep VM memory, permission decisions and worker scheduling in the host.
- `agent_followup(previous,new_options,input)` starts a fresh run only after
  `done`, with a new run ID and matching scope, protocol and model. A mismatch
  returns zero. Rebuild an authorized transcript with explicit speaker names
  on an identity change. Exclude another assistant's private provider items.
- `state.tokens` uses reported total tokens plus estimates for new items.
  Without a report, the fallback uses roughly four encoded bytes per token
  and skips opaque reasoning and checkpoints. Use `agent_set_tokens(state,n)`
  while ready for a host estimate that includes images or provider metadata.
- `agent_compact(state,0)` requests manual compaction while ready.
  `agent_compact(state,command)` handles a provider context rejection on
  the active model request. The loop allows one successful compaction per
  round. This uses the `compaction_trigger` input item supported by the Codex
  Responses transport. Enable it only on a compatible endpoint. The loop
  validates a single encrypted checkpoint before replacing history.
  Failed compaction keeps the original history. The run's used call IDs
  survive compaction. Chat context reduction is a host policy.

## Connecting the reference hosts

The same loop can run synchronously in a CLI or advance one event at a time
in a worker. For a durable host, commit the accepted event and the next
command's ticket in one transaction. If a worker disappears, check its
journal before resolving the pending call. Snapshot validation checks
consistency and relies on the host for storage integrity.

- **Collie** can use `agent/host.flex` and its existing custom `flexscript`
  definition. Keep the tool pending while the VM suspends for a permission,
  a worker or a UI action. Pass the serialized observation to `agent_result`
  when the program finishes. Keep the VM checkpoint and review grants with
  the host's execution record.
- **Biscuit** can use `agent` with its existing tool definitions and
  `max_calls` set to 4. Use `responses` for the shared OpenAI account or
  `chat` for Kennel. Include the assistant and account in the thread scope.
  Recheck file and execution grants before dispatch. Commit each result
  with its step record, including the last result before a round limit.

For either host, start with a fresh turn or import a completed history.
In-flight runs from an older loop need their original execution records.

## Tests

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
flexscript tools/flextest.flex -o /tmp/flextest
/tmp/flextest --mode all libs/agent/tests
```

The same fixtures exercise both JSON backends in native, interpreted and JIT
modes. They cover mixed batches, malformed responses, progress, refusals,
scope changes, stale completions, compaction, round limits and crash recovery.
