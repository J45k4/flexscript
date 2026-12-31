# Multiplayer in Flexscript

Import `"game/online.flex"` to run one authoritative server and local client prediction from the same Flexscript file. Import `"game"` for the full [engine](game.md), or `"game/multiplayer.flex"` for just the clock and replication code. All three work in native and Wasm builds. Only the optional socket adapters need a network runtime.

For a browser-hosted match on a static site, [`import "webrtc";`](../libs/webrtc/README.md)
provides peer-to-peer binary messages. Keep the simulation on one peer,
send inputs to it and send snapshots back over separate channels for each guest.

## Quick start

Save this complete eight-player room as `my-game.flex`.

```flex
import "game/online.flex";

fn game_open(host) {
    return game_room(host,1,8,0);
}
fn game_play(server,player,cmd) {
    return game_move_xz(player,cmd,72,5620,2800);
}
fn main() {return 0;}
```

With `flexscript` and `bun` on `PATH`, run the included chase example from a writable Flexscript checkout or unpacked library bundle.

```sh
flexscript scripts/play-online.flex examples/online/chase.flex
```

From any writable game project, pass the absolute path to `scripts/play-online.flex` and your game file. The runner resolves the SDK libraries and browser host from its own location and writes `build/online/game.wasm` into the current directory.

```sh
flexscript /path/to/flexscript/scripts/play-online.flex my-game.flex
```

Open http://127.0.0.1:5374/ in two tabs. Each tab joins as a separate player. Move with WASD, the arrow keys or a held pointer. In Chase, touch the gold star to score. Stop the host with Ctrl+C.

The default view covers 12 × 6.4 metres centred at the origin. It draws players as coloured discs with their public score, kind 2 objects as stars and other objects as markers. The controls send forward, back, left and right as bits 1, 2, 4 and 8. Space sends bit 16 for games that use it. If you limit the allowed buttons, keep the input bindings in sync.

Pass `--build-only` to generate `build/online/game.wasm` without starting Bun. The runner accepts `--compiler PATH` or `FLEX`. It binds loopback port `5374` by default and reads `GAME_HOST` and `GAME_PORT`. For two devices on a trusted LAN, bind the host's LAN address and open that address on both devices.

```sh
GAME_HOST=192.168.1.23 GAME_PORT=5374 flexscript scripts/play-online.flex examples/online/chase.flex
```

Substitute the host's actual address. The built-in runner serves one open, in-memory room at 60 Hz with snapshots every three ticks. It has no accounts, durable saves or matchmaking. `game_room(host,world,players,objects)` accepts 1 to 256 players with at most 256 entities in total. Every entity within 1,500 km is visible. The edit journal is disabled by default. Restart the host for a fresh session.

## Prediction, authority and hooks

The launcher calls two functions from your game. Keep `main` as the compiler entry point and initialise the game in `game_open`.

- `game_open(host)` creates the room. The server passes `1` and each client passes `0`. Both sides must agree on the positive world key, visibility limit and edit capacity. Inside `if host`, spawn initial objects with `game_server_spawn` or restrict buttons with `game_server_buttons`. Switch from `game_room` to `game_server` and `game_client` when you need more than 256 total entities, an interest radius or an edit journal.
- `game_play(server,player,cmd)` runs once per player input on both sides. During client prediction and replay, `game_online_predict` passes `0` for `server`. Keep deterministic movement outside `if server`, and put server-only actions such as scoring, collisions against other entities, spawning, despawning and world edits inside `if server`. Avoid irreversible side effects outside `if server` because reconciliation can replay commands. Treat `player` and `cmd` as borrowed for the call.

`game_move_xz(player,cmd,speed,xmax,zmax)` moves a player on X and Z from the low four button bits, scaling diagonals by 707/1000 and clamping to the given millimetre bounds. Read `game_input_x(cmd)`, `game_input_z(cmd)`, `game_input_buttons(cmd)`, `game_input_yaw(cmd)` and `game_input_pitch(cmd)` for custom movement.

Export optional hooks when the defaults are not enough.

- `game_join(server)` replaces the default grid spawn in `game_online_join`. Call `game_server_join(server,x,y,z)` and return the new player ID, or zero if the room is full.
- `game_tick(server,tick)` runs on the server once per fixed tick after `game_server_step` and before `game_online_step` drains player inputs. It runs even in idle rooms, so put autonomous entities, timers and round resets here.
- `game_received(client,kind,now)` runs on the client after each valid snapshot (1) or edit batch (2), with `now` in monotonic microseconds. Apply newly arrived world edits here.
- `game_reset(client)` runs on the client when a connection resets or closes, right after the replica and local controls clear. Clear client-side cached state here.

Two examples show how a game grows beyond the starter room.

- [Chase](../examples/online/chase.flex) is a short game on `"game/online.flex"` with scoring in `game_entity_value` and a moving gold star target. Run it with `flexscript scripts/play-online.flex examples/online/chase.flex`.
- [Relay](../examples/relay/src/play.flex) is a more advanced example with boost cooldowns, eight gold beacons, a 4,096-record edit journal, a custom canvas view and the `game_join`, `game_tick`, `game_received` and `game_reset` hooks. Run `flexscript examples/relay/run.flex` from the Flexscript root, then open http://127.0.0.1:5374/ in two tabs. Fly with WASD, the arrow keys or a held pointer, and press Space while moving to boost. The launcher supports `--build-only`, `--compiler PATH`, `FLEX`, `RELAY_HOST` and `RELAY_PORT`. Its 4,096-record journal is intentionally finite, so restart the host for a fresh session.

## Low-level simulation API

`"game/online.flex"` is a thin layer over `"game/multiplayer.flex"`. Use the primitives directly when you need a custom fixed-step loop, custom room limits or your own host. A client submits actions and view angles. It cannot choose its network identity, elapsed time or authoritative position.

### Server

1. Create a room with `game_server(world,players,entities,visible,radius,edits)`. The world key is a positive, game-defined compatibility number. Change it when rules, map or layouts change. Use matching limits on clients. An invalid configuration returns zero.
2. Reserve up to 256 player slots and up to 65,536 total entity slots, including the players. Set allowed button bits with `game_server_buttons(s,mask)` using a 16-bit mask. On connection call `game_server_join(s,x,y,z)` and bind its returned ID to the socket. Zero means no seat was assigned. Use `game_server_leave(s,id)` on every disconnect. Reused slots get fresh IDs.
3. Create other entities with `game_server_spawn(s,kind,x,y,z)` and retire them with `game_server_despawn(s,id)`. Player kind is 1. Game kinds are 2 through 65,535. Look up a live record with `game_server_entity(s,id)` or scan `game_server_slot(s,i)`. `game_server_players(s)` is the number of reserved slots. `game_server_capacity(s)` is the total slot count. An empty slot returns zero.
4. For each binary input call `game_server_input(s,id,address,bytes)` with the socket's bound ID. Disconnect on rejection. Inputs must be consecutive, starting at 1, up to 1,000,000,000. The accepted queue holds 16 commands per player.
5. Call `game_server_step(s)` once per fixed tick, then run the game. Update autonomous entities once per tick even if no commands arrive. Drain `game_server_next(s,id)` for each player, applying one command per returned pointer. A second command can consume time credited by an earlier idle tick. Each dequeue advances that player's acknowledgement. `game_online_step(s,tick)` runs this player drain and calls `game_play(s,player,cmd)`.
6. For each recipient, send successive nonempty `game_server_changes(s,id)` batches before `game_server_snapshot(s,id)`. These calls return byte counts in the shared `game_net_buffer(s)`. Copy or send before reusing it. Producing a batch advances that peer's cursor. A failed send requires disconnect. Send at most one snapshot per peer per tick.

The server always sends the recipient first. Within the 3D interest radius it prefers other players, then other kinds. Each group sorts by distance with stable ID as the tie-breaker. `visible` includes the recipient and ranges from 1 to 256, bounded by the slot count. Radius is in millimetres, up to 1,500,000,000. The selector scans the room per recipient, so size rooms for your own tick budget.

Use `game_entity_place(e,x,y,z)` for millimetres within 4,000,000,000,000 of zero, `game_entity_look(e,yaw,pitch)` for millidegrees (`yaw` within 1,000,000,000 of zero and `pitch` within 90,000 of zero) and `game_entity_state(e,flags,value)` for two public game-defined words. Keep private state elsewhere. Treat all entity pointers as borrowed. Use IDs across ticks and look up the record again.

### Client prediction and correction

Create `game_client(world,visible,edits)`. Wait for the first valid snapshot before sampling controls (`game_client_self(c)` becomes nonzero). Call `game_client_queue(c,keys,yaw,pitch)` once per simulation tick while `game_client_can_queue(c)` is true. It returns a sequence number or zero, including when the 128-command history is full. Stop adding inputs until room is available. The wire window is 16. The WebSocket adapters handle submission and acknowledgements.

After queuing or receiving, advance prediction with the **same deterministic movement function** that consumes commands on the server. `"game/online.flex"` provides `game_online_predict(c,limit)` for this loop, and `game_online_frame` runs it with a limit of 16.

```flex
fn game_online_predict(c,limit) {
    while limit>0 && game_client_next(c) {
        game_play(0,game_client_work(c),game_client_next(c));
        if !game_client_commit(c) {return 0;}
        limit=limit-1;
    }
    return 1;
}
```

Games built directly on `"game/multiplayer.flex"` use the same bounded loop with their own movement function. Each commit records a checkpoint. If the server acknowledges a matching pose and revision, the client can keep the prediction. A correction starts from the new authoritative pose and replays unacknowledged commands. Bound replay per frame and avoid irreversible effects inside predicted code. `game_client_due(c)` counts remaining simulation work. `game_client_pending(c)` counts all unacknowledged inputs, including unsent ones.

Render `game_client_local(c)` for the last complete local prediction. Read `game_client_entity(c,0)` for the server's view. Iterate remote records from index 1 to `game_client_count(c)-1`, or look up a specific entity with `game_client_find(c,id)`. `game_client_lerp(c,index,axis,fraction)` interpolates by ID even when rows reorder. Axes 0 to 4 are x, y, z, yaw and pitch. The fraction runs from 0 to 1,000,000 over a snapshot interval.

### World edits

`game_server_edit(s,kind,a,b,c,d)` appends a public operation and returns its revision starting at 1. A zero return means invalid kind (valid kinds are 1 to 65,535) or full journal. Check the return before changing the associated world state. Up to 65,536 operations can be reserved. Set `edits` to zero to disable the journal.

On each client apply new records in order through `game_net_revision(c)` using `game_net_edit(c,revision)`, `game_edit_kind(edit)` and `game_edit_word(edit,index)` for indices 0 to 3. Validate game-specific fields before using them. All clients receive the full session history, including late joiners. No history is silently overwritten. On reconnect reset application state as well as the replica. The server sends a fresh baseline.

## Devices

- [Bun game runner](../libs/game/net/play.js) exports `playOnline(file,options)`. It loads one Wasm file, serves identical bytes to the host and every browser at `wasmPath` (default `/game.wasm`), exposes the built-in or custom `page` and `script` alongside `/client.js` and `/controls.js` and starts `serveOnline`. See [Relay's host](../examples/relay/src/serve.js) for serving a custom view.
- [Bun host](../libs/game/net/host.js) exports `serveOnline(exports,options)` for `"game/online.flex"` games and `serveGame(exports,room,options)` for custom wiring. `serveOnline` calls `game_open(1)`, optional `game_join`, optional `game_tick` and `game_online_step` at 60 Hz with snapshots every three ticks. `serveGame` takes a synchronous `step(room,tick)` and optional `join(room)`, `leave(room,id)`, `authorize(request)` and HTTP `fetch(request)`. Both return `port`, `players` and `stop()`.
- [Browser or Bun client](../libs/game/net/client.js) exports `connectOnline(exports,url,options)` for `"game/online.flex"` games and `connectGame(exports,client,url,options)` for custom wiring. `connectOnline` calls `game_open(0)`, owns `game_online_controls()`, invokes optional `game_received` and `game_reset` hooks and returns `client`, `ready`, `lastSnapshot`, `input(keys,yaw,pitch)`, `point(x,z,active)`, `frame(time)` and `close()`. `connectGame` accepts `received(kind)`, `status(state,code,reason)` and `retryMs` (set `retryMs` to `0` to disable retries), and returns `ready`, `flush()` and `close()`. See [Relay's browser adapter](../examples/relay/src/browser.js).
- [Linux client](../libs/game/socket.flex) is an optional `import "game/socket.flex"` using the native WebSocket library. `game_socket_open(c,host,service,path,tls,timeout)` takes a decimal port string, TLS options or zero, and a timeout in milliseconds. Use `game_socket_flush` and `game_socket_receive` with the replica, socket and timeout. Receive returns 1 for snapshots, 2 for edits, 3 for ping or pong, 0 for close and -1 for failure. Call `game_socket_close(c,socket)` to release it. Calls block. See the [native peer test](../tests/game/net-peer.flex) in a checkout.
- For a custom ordered transport, send `game_net_input_bytes()` bytes from `game_client_output(c)` while it returns a pointer. Mark each accepted message with `game_client_sent(c)`. Validate incoming size against `game_net_capacity(c)` before copying into `game_net_buffer(c)`. `game_client_receive(c,address,bytes)` accepts snapshots (1) or edit batches (2). Treat zero as a protocol error. Use `game_client_reset(c)` on a new stream.

The Bun host rejects mismatched browser origins and accepts native peers with no `Origin` header. This check and the public world key do not authenticate a user. For private rooms, supply `authorize(request)` to check access before upgrade and use an appropriate TLS endpoint. Apply game-specific checks to actions and keep secrets out of the replicated state and shared Wasm code.

## Wire format and checks

Each ordered binary message consists of little-endian 64-bit words. Public entity and edit fields are signed. The packet tags identify version 1. Control sequences start at 1. Snapshot ticks increase strictly within a connection.

| Message | Header words | Payload |
| --- | --- | --- |
| Input | `0x474d0101, sequence, buttons, yaw, pitch` | None |
| Snapshot | `0x474d0102, world, tick, recipientAck, revision, count` | `count` rows of `id, kind, x, y, z, yaw, pitch, flags, value` |
| Edits | `0x474d0103, world, priorRevision, count` | Up to 64 rows of `kind, a, b, c, d` |

The engine checks lengths, sequence and revision order, input bounds, row identity and pose limits before accepting a message. The format is inspired by Setaworld's authority and prediction model. Setaworld's version 38 game protocol, map rules and persistence remain application-specific. Its existing server requires its own client. Local worker frame helpers remain available separately.

Run `flexscript scripts/test-game.flex --multiplayer` from a checkout with Flexscript, OpenSSL 3 and Bun. This runs the portable checks natively and on Wasm, exercises a native peer against a Wasm host, and checks all 32 clients' views of a room with 3,072 entities. The full game suite also runs these checks and requires a compiler with native GUI callback support. The source bundle and installer include the examples and the devices. `scripts/sync-game.flex` copies only the portable engine subset for projects that provide their own host and transport.
