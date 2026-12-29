# Web services in Flexscript

A native Linux x86-64 application can import the HTTP server, Monolith request
helpers, auth, OAuth, MCP, encoding and date libraries independently. The
[clock service](../examples/web-services/tools.flex) uses the libraries without
a database. It exposes a public `elapsed` tool and a `clock` tool that requires
the `clock:read` permission. The same permission protects `GET /clock`.

From a checkout with a built compiler and libsodium installed, start the example
on IPv4 loopback. Omitting `CLOCK_KEY` leaves the protected tool inaccessible.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
build/flexscript examples/web-services/tools.flex -o build/clock
build/clock 8078
```

Send a request from another terminal.

```sh
curl -sS http://127.0.0.1:8078/mcp -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"elapsed","arguments":{"from":"2026-03-29T02:30:00+02:00","to":"2026-03-29T04:30:00+03:00"}}}'
```

The result contains 3,600 seconds. To exercise the protected tool, supply
`CLOCK_KEY` in the process environment and send that value as a bearer token.
Use a random 32-byte value encoded as unpadded base64url. This example has
one fixed key and no registration or token endpoints.

## HTTP and Monolith

`import "http/server.flex";` supplies a nonblocking Linux HTTP/1.x listener.
The separate `import "http";` supplies the [HTTP client](../libs/http/README.md).
The listener accepts origin-form targets, checks framing, and closes each
connection after one response. It rejects transfer encoding, duplicate Host
or Content-Length fields, invalid header bytes and headers over 8 KiB. It
binds to 127.0.0.1. Terminate public TLS in a reverse proxy.

1. Call `http_server_listen(port, max_body, budget, deadline_ms)` before
   taking an arena mark. The return value is a server handle or zero.
   Each of 64 active slots can hold a 16 KiB receive buffer. A larger
   contiguous request counts its entire size, including headers, against
   the shared budget. The body cap is independent.
2. Call `http_server_poll(server, delay_ms)`, then drain `http_server_next`
   until zero. A positive status selects `http_server_current(server)`.
   Status 200 means the headers are ready. Validate host, origin and route
   before `http_server_receive(server)`. Zero from receive means more bytes
   are needed. Leave that connection open and continue draining the poll.
3. Only a 200 from receive gives a complete `http_server_body(server)`.
   Use `http_request_length(http_server_request(server))` for its size.
   The bytes can contain NULs and have no guaranteed trailing terminator.
   Header fields live in the current arena. Use `http_request_header` for
   one field and `http_request_repeated` to reject ambiguous credentials.
4. Send with `http_send_bytes(fd, head, status, type, bytes, size, extra)`
   or send headers separately. Additional headers must be trusted, complete
   CRLF-terminated lines. Close with `http_connection_close`. Holding a
   connection releases its receive buffer immediately. A status of -1
   reports a disconnected held connection. Release its context and close it.
5. Reset the arena after draining each poll. Keep connection contexts in
   longer-lived storage. Call `http_server_stop` when shutting down.

`import "monolith/requests.flex";` combines the header and receive phases and
adds routing, query parameters, forms and SSE. One listener is active per
process. Existing form applications can continue to call `web_run` via
`monolith/web.flex`. The keyed [Monolith UI](monolith.md) has its own entry point.

```flex
let mark = m_mark();
while 1 {
    m_assert(web_poll_begin(100), "Poll failed");
    let status = web_next(0, 0, 1);
    while status {
        if status == 200 { handle_request(); }
        else if status == -1 { abandon_request(web_current()); }
        else { web_reply(web_fd(), status, "text/plain", web_status(status), ""); }
        web_finish();
        status = web_next(0, 0, 1);
    }
    m_reset(mark);
}
```

Initialize with `web_listen` before the mark. The first two arguments of
`web_next` are the configured public authority and origin, or zero for local
requests. The last argument enables PUT, PATCH, DELETE and OPTIONS in addition
to GET, HEAD and POST. The guard checks Host, rejects bodies on reads and
checks Origin when supplied on mutations. Cross-site mutations are rejected.
Handlers still own authentication and CSRF checks. To enforce a route policy,
use the [permission dispatcher](#route-and-record-permissions).

- `web_route(method, path)` and `web_prefix(prefix)` inspect the active request.
  Pass zero as the method to match any allowed method.
- `web_form(bytes, size)` replaces the query fields with up to 64 unique
  decoded key/value pairs. Check its return value before reading `web_get`,
  `web_has` or the indexed `web_field_name` and `web_field_value` helpers.
  Invalid forms leave the field set empty.
- `web_subscribe` and `web_publish` maintain a revision stream on channel 1.
  Use `web_stream_start(channel, context, initial)` for custom channels
  above 1. Send complete SSE frames with `web_stream_send`. The caller must
  recheck permission to publish private data to a retained channel.
- `web_defer(context)` transfers the socket to the deferred list. Use
  `web_pending(i)`, `http_connection_context` and `http_connection_fd` to finish
  later, then release the context and `web_close` the socket. Handle disconnect
  status -1 the same way. Keep neither the body nor any request-arena pointer.
  [The transport fixture](../tests/web-services/server.flex) shows both cases.

## Route and record permissions

Import `monolith/permissions.flex` in a native Linux x86-64 app. Create a
table before taking the request arena mark. Permission names form one
space-separated declaration of up to 63 scopes. Use `web_permissions("")`
when the app only needs account checks. Check every registration at startup.

```flex
import "monolith/permissions.flex";

fn read_list(method, path, subject, params, context, table) {
    let id = m_number(j_value(j_first(params)));
    let actor = web_actor(subject);
    // Load the membership for this actor and list before returning data.
    return load_visible_list(actor, id);
}

fn list_routes() {
    let table = web_permissions("lists:read lists:write");
    m_assert(web_protect(table, "GET HEAD", "/lists/:id", "login",
        "lists:read", native_callback(read_list)), "Invalid list route");
    return table;
}
```

The application supplies `load_visible_list` and authenticates the request.
Build a new subject from the verified account ID, session and API key handles,
current administrator flag, and granted scope names. Pass zero for an absent
credential. A zero subject represents a guest.

```flex
let subject = web_subject(table, actor, session, api_key, is_admin, granted_names);
let result = web_dispatch_route(table, web_method, web_path, subject, context);
```

| Guard | Requirement |
| --- | --- |
| `public` | Explicitly open, with an empty required scope set |
| `login` | Positive authenticated account ID |
| `browser` | Signed-in session with no API key |
| `admin` | Signed-in administrator, including an authenticated key |
| `admin-browser` | Both administrator and browser requirements |

Protected routes also require **every** declared scope. Administrators receive
no implicit scopes. A subject issued for another table is rejected. Share the
same bit assignments with MCP using `mcp_registry(web_scope_index(table))`
and `web_granted_scopes(subject)`. Rebuild the subject after authentication on
every request, including requests on behalf of an existing grant.

- Register verbs explicitly, including `HEAD`. Each method and path may occur
  once. A duplicate in a group rejects the entire group. Guard and scope names
  must be known. Route paths have up to 32 segments and 8,192 bytes.
- Supply a raw absolute path without a query string. Segments accept ASCII
  letters, digits and `-._~`. Empty segments, trailing slashes outside the
  root, dot segments and percent escapes are rejected. `:id` matches one
  positive decimal signed-word ID without leading zeros. `:key` matches one
  valid segment. Overlapping siblings are rejected at registration.
- Dispatch calls the registered six-argument callback with the method, path,
  subject, JSON array of captured strings in order, caller context and table.
  Handlers return a nonnegative application result. A negative dispatch result
  is an HTTP error. The values `-401`, `-403`, `-404` and `-405` indicate missing
  login, denied access, unknown path and undeclared method respectively.
- Use `web_route_status(table, method, path, subject) == 200` to decide which
  controls to show. It runs no handler. Dispatch always checks again.

Use the same record policy for scans, detail reads, writes and cached results.
For example, given roles 1 for viewer and 2 for editor, use
`web_require_acl(actor, list_id, member_id, member_list_id, role, 1, 2)`
for reads and change the sixth argument to 2 for edits. This checks both
identities and the current role. Editors inherit read access. Missing or
out-of-range roles fail. Pass IDs from a membership in the correct resource
collection. Filter before counting, sorting or paging.

The individual predicates are `web_require_login(actor)`,
`web_require_admin(actor, is_admin)`, `web_require_owner(actor, owner)`,
`web_require_role(role, required, highest)` and
`web_require_scope(granted_mask, required_mask)`. The last predicate rejects
an empty requirement. Use `web_scope_mask(table, names)` to convert names.
These predicates return a boolean. The caller must handle denial.

## Optimistic updates and offline sync

Applications opt in by resource. The browser library stores a confirmed
snapshot and a queue of pending operations in IndexedDB. The native API
makes retries safe across process restarts with a receipt in the same
FlexDB transaction as the application write. Use the independent
[decision library](../libs/monolith/sync.flex) if your application supplies
its own storage.

### Native example

Build the [single-user notebook](../examples/web-services/sync.flex)
from the SDK root. Each invocation opens the database in a new process.
The two additions below both print `{"id":1}` on a new database. Changing
the label under the same operation ID fails.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
build/flexscript examples/web-services/sync.flex -o build/notes
dir=$(mktemp -d)
db="$dir/notes.flexdb"
session=$(build/notes "$db")
client=16690fd2-b589-4e8d-a5a2-f333d0542727
op=96025e8a-e531-4a60-b5b8-d715547c7c97
build/notes "$db" "$session" "$client" "$op" "Buy milk"
build/notes "$db" "$session" "$client" "$op" "Buy milk"
```

A web application imports `monolith/sync-flexdb.flex` and registers its
resources once in a long-lived arena. Use `mono_sync_registry()` with
`mono_sync_register(registry, "notes", mono_sync_optimistic() | mono_sync_offline())`.
The registry limits eligible resources. The application still controls
authentication, route permissions, row visibility, validation and
serialization. The server cannot tell whether an operation originated offline.

1. Initialize the application schema and call `mono_sync_init(db, q)` in
   a write transaction. Commit on success and roll back on failure. Two tables,
   `mono_sync_epochs` and `mono_sync_receipts`, must travel with the data.
   Use `mono_sync_check(db, q)` for a cold copy. It checks schemas, the
   active session, receipt shapes, count and charge.
2. On session discovery, call `mono_sync_session(db, q)` inside a serialized
   write transaction. Return the committed UUID as `sync_session`. Discovery
   rotates a full generation atomically. A restart preserves the current one.
3. Before dispatch, validate the envelope with `mono_sync_envelope(body,
   actor, account)`. It returns 200, 400 or 401. Derive the actor and account
   from the authenticated request. Older clients may omit `account`. Require
   the field separately if your application needs it. A batch has 1–50
   operations. Use a separate transaction for each.
4. Allocate a `mono_sync_ticket()` and call `mono_sync_prepare(ticket, db, q,
   registry, actor, client, session, resource, op)` before changing the
   operation or filling defaults. Use UUIDs for client, session and operation.
   An operation ID is unique across clients within a generation. Reuse the
   original encoded operation, including field order, on retry.
5. On 200, `mono_sync_previous(ticket)` identifies a stored receipt. Recheck
   the caller's access to both the stored projection and the current record
   before returning any saved data. When acknowledging a deletion, return
   only its ID and deletion flag. A 409 means the attempt needs review.
   Reject all other errors without changing application data.
6. On 201, resolve typed references with `mono_sync_dependency(ticket, resource,
   operation, local)`. Provide either a prior operation ID or a negative
   creation ID, with zero for the other argument. The returned receipt must
   also pass current access checks. Compare versions and apply the write.
   `mono_sync_advance(previous, proposed, ceiling)` yields a strictly newer
   version or -1. All writers of a versioned resource must advance its version.
7. Stage the response with `mono_sync_stage(ticket, encoded)`. Commit the
   write and receipt together, report success only after commit, and roll
   everything back on error. Keep tickets and borrowed rows inside that
   transaction. A successful browser operation expects status 200 and a
   result containing a positive safe integer ID.

A generation holds up to 10,000 receipts within a 32 MiB logical budget.
Each nonempty response costs its encoded byte length plus 256 bytes. Reserve
a full 262,144-byte slot before a new operation. Discovery retires the whole
generation when another slot cannot fit. A stale session always conflicts.
There is no deduplication guarantee for an operation deliberately resubmitted
under a fresh session or after restoring an older backup.

### Browser example

Serve the three ES modules from the same directory. With the default transport
the host implements authenticated `GET /api/offline/snapshot`, `GET
/api/offline/sync` and `POST /api/offline/sync`. This example is for creating
notes. The snapshot includes `account`, `user.id` and `notes`. The application
supplies `account` and `render`.

```js
import { defineSync, OPTIMISTIC, OFFLINE } from "./sync.js"
import { createSyncStore } from "./sync-store.js"

const model = defineSync({
    resources: {
        notes: { path: "/notes", methods: ["POST"], mode: OPTIMISTIC | OFFLINE },
    },
    prepare(snapshot, entry) {
        if (!entry.body.label.trim()) throw new Error("Enter a label.")
    },
    apply(snapshot, entry, result) {
        snapshot.notes.push(result ?? { id: entry.local_id, ...entry.body })
    },
})
const store = createSyncStore({ name: "notebook", model })
await store.start(account, state => render(state && model.viewOf(state)))
await store.save("/notes", "POST", { label: "Buy milk" })
```

`OPTIMISTIC` shows pending edits. `OFFLINE` permits enqueueing while offline.
Either option can be used alone. Both preserve an admitted operation through
connection loss. `prepare` and `apply` are synchronous. Validate against the
projection passed to `prepare`. Update only the supplied copy in `apply`.
A null result means a local preview. The server should return the confirmed
record for a successful write. For editing, capture `expected_updated_at`
or `base_operation_id` and mark pending versions with their operation ID.
See the [data model tests](../tests/web-services/sync.test.js) for examples.

When a write also updates a second record of the same type, commit both
writes and their response in one transaction. Include the other record's
ID and its old and new version strings in the response. On confirmation,
update this record in the supplied snapshot and return
`{ revision: { id, before, after } }` from `apply`. The ID must be positive
and distinct from the main result ID. Both versions must be nonempty and
different. The store advances only unsent edits of that record whose
`expected_updated_at` equals `before`. Edits linked to an earlier operation
keep that dependency. Check access to both records on replay, and use the
versions from the original commit so a concurrent edit still conflicts.

- Allow explicit collection actions with `create: ["start"]` and member
  actions with `member: ["stop"]`. Default methods are POST for collections
  and PATCH or DELETE for individual records.
- Declare typed temporary references with `references: { "body.book_id":
  "books" }`. Only declared fields and targets of the corresponding type are
  rewritten. Use the same `group` for operations that must wait together.
  A rejection suppresses that group's later edits and dependent previews.
  Independent groups can still sync.
- The store persists the exact envelope before POST and checks the account,
  user, client and operation on replay. A POST carries `account`, `user_id`,
  `client_id`, `sync_session` and `operations`. The response contains
  `results` rows with `id`, `status` and `result` or `error`. The built-in
  sender delivers one operation at a time. Each new entry discovers the
  current session, even when the previous entry filled the ledger. An
  attempted entry always retains its original session. Supply a custom
  `request(path, body)` or pass `request: syncTransport("/your/prefix/")`.
- Start one store per page. Use a distinct database name per app. Supply an
  authenticated account key, or omit it in a public offline shell to resume
  the active copy. Call `deactivate()` on sign-out and `close()` on teardown.
  A retired tab cannot sign out a later activation. Browser storage persists
  across sign-out. Clearing it loses unsent work.
- Call `refreshSnapshot()` on server change events. Revisions and activation
  tokens guard delayed responses. Web Locks serialize sends where available.
  Concurrent sends without locks reuse the same saved envelope. Use `retry()`
  to retry queued failures, or `discard()` after explicit review to clear all
  pending operations for the account and refresh when online.

For offline navigation, load [sync-worker.js](../libs/monolith/sync-worker.js)
in a classic service worker and call `monoSyncShell({name, revision, files,
fallback, navigate})`. List only public, same-origin paths in `files`, including
the fallback document and every imported module. Change `revision` when
any asset changes. The worker installs those assets without credentials and
uses the fallback on a failed navigation when `navigate(url)` allows it.
Leave private pages, snapshots, API calls and credentials out of this cache.

## Authentication and OAuth

`import "auth";` uses libsodium for randomness, password hashing and comparison.
Call `auth_crypto_init` once and stop startup on failure. Functions use the
same arena as the HTTP library. Keep long-lived tables and the dummy password
hash in the startup arena.

- `auth_issue(prefix, now, lifetime)` creates a credential with a random
  43-character suffix. Times are milliseconds. Use a positive lifetime for
  sessions. Zero explicitly creates a non-expiring key. Return `auth_secret`
  only at issuance, store `auth_hash` and `auth_expires`. Check the digest
  against a stored row and verify expiry and account state on each request.
- `auth_source` gives any explicit Authorization header priority. A bad bearer
  does not fall back to a cookie. `auth_cookie` rejects repeated names.
  `auth_session` and `auth_browser` separate browser-only actions from API keys.
- `auth_password_hash` checks UTF-8 length, nonblank input and the byte limit.
  Supply `auth_password_matches` with a dummy hash to run a password check for
  missing accounts. `auth_rate_table` allocates a fixed number of source slots.
  Use a monotonic clock with `auth_rate_slot`. Active slots cannot be evicted
  to bypass a limit. Counters are independent within one time window.

### Passkeys

`import "auth/passkeys.flex";` uses the [native FIDO verifier](../libs/fido/README.md).
The server needs no USB device, libfido2 or libsodium for these ceremonies.
`auth_passkeys_init()` remains a compatibility no-op. The rest of `auth` and
`oauth` retain their existing initialization requirements.

1. Allocate `table=auth_challenges(capacity)` in persistent arena storage.
   Serialize access and use a trusted RP ID such as `example.org` and an
   exact configured origin such as `https://login.example.org`. Bind each
   attempt to a server-selected session or invitation. Authorize enrollment
   for that account before starting registration.
2. Call `auth_passkey_begin(table,rp,origin,binding,creating,uv,now,ttl)`.
   Use 1 for registration and 0 for login. Use `uv=1` for user verification.
   Times are milliseconds and the permitted lifetime is 1–300000. Send the
   returned base64url challenge to the browser. Reject a zero result. A new
   challenge with the same binding and policy supersedes the earlier one.
   The bounded table evicts its oldest issued entry when full.
3. Pass the parsed browser credential to
   `auth_passkey_register_once(table,rp,origin,binding,now,credential,uv)`.
   Request anonymous attestation (`none`). Reject zero and duplicate IDs.
   Persist the returned `credential_id`, `public_key` (base64url COSE),
   `counter` and `backup_eligible` with the account and its opaque user ID.
4. For login, load the trusted credential row for that account. Call
   `auth_passkey_login_once(table,rp,origin,binding,now,credential,row,handle,uv)`
   with the base64url user ID. Reject a negative result. Atomically update
   the counter against the previous value before granting a session. A
   counterless device can return zero on successive fresh challenges.
   For username-less discovery require a nonempty returned user handle and
   resolve its account and credential together before calling this API.

Both finish calls consume a matching challenge before parsing the response,
including on failure. The verifier checks the original client bytes, ceremony,
origin, challenge, RP hash, credential ID, signed flags and signature. It
rejects cross-origin requests. It supports ES256, Ed25519 and the legacy
[RS256 profile](../libs/fido/rs256.md). Keep the challenge table in one
process or use shared transactional storage and the lower-level
`auth_passkey_register` and `auth_passkey_login` with a freshly consumed
challenge. Existing split calls to `auth_passkey_client`,
`auth_passkey_enroll` and `auth_passkey_verify` remain available.

### OAuth

`import "oauth";` supports public clients, authorization codes and S256 PKCE.
Initialize libsodium as above. The host supplies trusted issuer and resource
URLs, client registration, consent UI, persistent state and transactions.

1. Use `oauth_server_metadata` and `oauth_resource_metadata` for discovery.
   Validate registered callback URLs with `oauth_valid_callback`, then require
   exact membership with `oauth_registered_uri`. `oauth_grant_types` returns
   -1 for invalid input, 0 for code-only and 1 for code plus refresh.
   `oauth_refresh_allowed` requires an explicit legacy fallback decision.
2. `oauth_start`, `oauth_phase` and `oauth_consent_bound` check the request,
   authenticated owner, session binding, CSRF and registration. `oauth_decision`
   returns 0 to reject, 1 to consume a denial or 2 to issue a code. Bind the
   code to the granted scopes, client, callback and resource. Pass a code or
   zero for denial to `oauth_callback_url`.
3. Check `oauth_active_grant`, `oauth_verify_pkce` and `oauth_exchange` before
   consuming an authorization code. `oauth_refresh` returns 0 to reject, 1 to
   rotate or -1 to revoke a replayed token family. Recheck client, resource
   and grant type before rotation. Commit replay revocation before returning
   an error. `oauth_bearer` and `oauth_revoke` use the current grant state.
4. `oauth_issue` prepares an access credential and optional refresh credential.
   Rotation preserves the previous deadline. Atomically consume the prior
   credential and store only the new digests, kinds, grant links and deadlines.
   Return `oauth_token_response` after a successful commit. The host chooses
   scopes and checks current authority on each use.

## MCP tools

`import "mcp";` exposes a JSON-RPC dispatcher, a tool registry and a schema
validator. `mcp_method` returns 0 for notifications, 1 for initialization,
2 for ping, 3 for discovery, 4 for calls and negative JSON-RPC error codes
for invalid requests and unknown methods. Notifications run no handler.
`mcp_initialize`, `mcp_rpc` and `mcp_tool_result` construct response objects.

Create a scope index from a space-separated declaration with `mcp_scope_index`.
Bits follow declaration order, with up to 63 scopes. Unknown words produce
an invalid mask. `mcp_register(registry, tool, open, tag)` rejects unknown
permissions, duplicate names and implicit unscoped tools. Keep registrations
and their metadata in the startup arena, treat them as immutable after startup,
and use `mcp_list_tools` for discovery. `mcp_tool_tag` returns the host's opaque
handler identifier.

Look up `mcp_registration`, authorize the resulting entry, then validate
arguments. `mcp_authorized` accepts any complete OAuth security scheme in
`_meta.securitySchemes`. Every scope inside that scheme must be present.
Use `mcp_granted_scheme` to get the zero-based index of the first match or
`-1` on denial. Use `mcp_authorized_for` to restrict a request to one scheme
by index when access depends on the target. An open tool still requires any
authentication policy applied by the HTTP host.

`mcp_validate(schema, input, hook, context, error)` returns a fresh tree or
zero. An optional error word receives the rejected field name. Inputs are
rebuilt in schema order and defaults are validated. The supported subset
includes closed objects, required fields, arrays, nullable values, `anyOf`,
string enums and lengths, calendar dates and timestamps, integer and decimal
bounds, booleans and null. Decimal numbers use six fractional places.
Validation bounds recursion at 32 levels and 65,536 node visits.

Use trusted definitions from this subset. This is a specialized validator.
It does not interpret arbitrary JSON Schema keywords or regex syntax.
A pattern requires an application hook. Pass a synchronous native callback
with `(context, name, spec, value, depth, unused)` and return the input node,
a normalized replacement or zero. Hooks should be side-effect free because
more than one `anyOf` branch can be attempted. Check cross-field constraints
and resource ownership in the handler before performing writes.

## Encoding and time

- `import "encoding";` provides unpadded base64url and URI component encoding.
  Use `enc_base64url_size` for decoded byte lengths after a successful
  `enc_base64url_decode`. `enc_url_decode(bytes, n, form)` interprets plus as
  a space only in form mode. It rejects invalid UTF-8, NUL and malformed escapes.
- `json/nodes.flex` adds bounded byte-span parsing, traversal, updates and
  shallow read-only child references to `json/tree.flex`. `json/decimal.flex`
  parses fixed-point decimals and scientific notation. `j_invalid_decimal()`
  marks invalid or out-of-range results outside the safe integer range.
- `import "datetime";` works with millisecond timestamps from UTC year 0001
  through 9999. Check `dt_valid`, including for negative timestamps.
  `dt_instant` parses offset timestamps and `dt_iso` formats UTC.
  Use `dt_zone_exists` to validate zoneinfo names. `dt_set_zone` changes
  process-global TZ. Save and restore it before yielding or processing
  another request. In a fold `dt_zoned_instant` prefers the supplied offset.
  For a gap it selects the closest later local reading. `dt_preset` computes
  calendar boundaries independently of the elapsed length of the day.
- `dt_intervals(from, to, capacity)` works on half-open periods. Add rows in
  nondecreasing start order using `dt_add_interval`, with an opaque tag per
  row. `dt_interval_page` takes an overlap flag, a minimum duration in
  milliseconds, a zero-based offset and a limit. Use `dt_match_count`,
  `dt_match_more` and `dt_match` to consume the result. Pair tags identify the
  original records. An overlap search stops after the first extra match.

## Reproducing verification

Run the following from the SDK checkout or the unpacked source-library bundle.
Supply the compiler path explicitly when the compiler lives elsewhere.

```sh
sh scripts/verify-web.sh build/flexscript
sh scripts/verify-sync-models.sh build/flexscript
python3 scripts/test-web.py --compiler build/flexscript
bun test ./tests/web-services/sync.test.js
```

The proof gate uses `flexscript verify --defer-memory-aliases --no-trusted`.
It checks all declared roots and requires a checked call path to every
function in the selected production modules. Deliberate mutations on
temporary copies must yield concrete, replayed counterexamples for the
intended function. Both the credential scan and the security scheme scan
use `//%` loop clauses. These are enabled in the verification copy because
the schema expander cannot parse contracts. An arbitrary observed position
proves the prefix property at every step in each scan.

The [contracts](../tests/web-services/proofs) check policy decisions
under supplied lookup, comparison and persistence results. They cover
OAuth lifecycle rules, PKCE syntax, authorization alternatives, passkey
challenge consumption, rate counter updates, HTTP framing decisions and
receive buffer accounting. The [Monolith contracts](../tests/web-services/proofs/permissions.flex)
check subject storage, registration table binding, guard and scope decisions,
handler selection and resource membership. Native tests exercise path matching,
registration collisions, callback invocation and HTTP responses.
Other checks cover byte alphabets, timestamp
arithmetic, interval clipping and the memory effects of pagination.
The separate native executable exercises all accepted credential lengths
and byte positions, supported calendar days and Base64url input sizes.

The [sync contracts](../tests/web-services/proofs/sync.flex) check admission,
optimistic visibility, dependency handling, account and client binding,
activation changes, acknowledgement, replay, secondary revisions, version advancement, receipt
capacity and ticket consumption. The proof gate checks that the browser's
decision functions are identical to the Flexscript source after changing
the function declarations. Browser callers must supply flags and safe
integers. This check covers the shared expressions. Browser execution,
IndexedDB, callback logic and the full storage adapter have separate tests.

Both shell commands run all nine [sync models](../tests/web-services/sync.smt2)
through the compiler's native model verifier. Each model needs a concrete,
replayed starting state and a checked refutation of its violation. The runner
then breaks each of the nine transitions in turn. Every fault must produce
a counterexample while the other eight claims still pass. Examples include
separating the data and receipt commits, reading another group's queue state
and accepting a new entry when all 10,000 slots are in use.

The scripts also run Z3 when it is on PATH. Set `Z3` to an executable to
require an independent check of both the models and all printed assignments.
Set `FLEXSCRIPT_MODELS_NATIVE_ONLY=1` to run the compiler alone. A stale
compiler, inconclusive proof, failed negative control or solver disagreement
fails the gate. The compiler itself never invokes Z3.

The commit model assumes a single writer, atomic crash recovery, fresh
session identities and correct receipt lookup. The version model checks
the upper bound for arbitrary nonnegative signed 64-bit limits. The
compiler checks the selector and the bound through UTC year 9999.
The native suite separately interrupts writers before staging, before
commit and after commit, and fills both receipt limits on disk.

The formal claims apply to the stated functions under their preconditions.
They do not establish whole-server correctness, atomic storage, cryptographic
security, FFI behavior, calendar data, socket I/O or compiler correctness.
The separate Python test driver compiles the native checks, example and
transport fixture and talks to them on disposable loopback ports. It needs
Python 3, libsodium and system zoneinfo including Europe/Helsinki.
