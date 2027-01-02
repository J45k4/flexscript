# Flexscript game engine

The installed `game` library provides fixed-step simulation, player input, kinematic collision, humanoid ragdolls, triangle batches, audio processing and [multiplayer](game-multiplayer.md). It has no graphics, filesystem, network or game asset dependency. Native and browser applications can use the same Flexscript world, SetaScript actors and materials.

## Start a game

With the libraries installed, the smallest simulation is a regular Flexscript program.

```flex
import "game";
fn main() {
    let c=game_clock(60,8);
    let floor=game_solids(1);
    game_solid(floor,-5000,-100,-5000,5000,0,5000);
    let player=game_character(0,0,0,200,1000);
    game_advance(c,0);
    let ticks=game_advance(c,50000);
    while ticks>0 {
        game_walk(player,floor,80,0,0,8);
        ticks=ticks-1;
    }
    return game_x(player)!=240;
}
```

Each world owns its clock, input records, character records and collision set. Allocate them once. All distances are integer millimetres. Velocity is in mm per simulation tick. The Y axis points up.

- Send monotonic microseconds to `game_advance`. The first sample sets the time origin. A delay returns at most the configured catch-up limit and preserves the fractional tick. `game_clock_alpha` gives that fraction in millionths. Reset the clock after suspension.
- Send action bitmasks through `game_input_sample` on input changes. Read `game_input_held` and consume `game_input_pressed` once per simulation tick. Rapid taps survive frames with zero ticks. Clear the input on focus loss. `game_move_key` translates USB HID W, S, A, D and forward/back arrows to bits 1, 2, 4, 8. Games select additional bindings.
- Place the character outside the solids. `game_walk` sweeps X, Z and Y against static boxes, with sliding and a grounded jump impulse. Use positive gravity. The controller handles thin walls and ceilings. The optional ragdoll module uses the `physics` rigid-body library.
- To add multiplayer, import `game/online.flex` and supply `game_open` and `game_play`. Try `flexscript scripts/play-online.flex examples/online/chase.flex` in two tabs. See the [quick start and lower-level API](game-multiplayer.md) for a custom renderer, server rules and world edits.
- For local workers, `game_authority_batch` admits a bounded number of ticks when the previous job has completed. `game_snapshot_bytes` and `game_snapshot_payload` check a marker/value pair per tick, opaque payload words, and a final marker/revision pair. Check received byte counts against owned buffer capacity first. The game validates the snapshot contents before copying an accepted baseline with `game_copy_snapshot`. Transport, tick ordering and gameplay validation belong to the application.
- Call `as_audio_init(rate)` before using the Q15 oscillators, envelopes and filters. `as_mix_channel` mixes three buses with gain in thousandths and applies a soft limiter. `as_stereo_s16` writes four little-endian bytes. Synthesizer rate, oscillator table and noise seed are module-wide.

## Attach a first-person camera

Give the local player a retained node and attach the camera once. The
player's simulation can run at a fixed tick rate while the camera follows
the pose submitted for each display frame. The same code works on native
and WebAssembly targets.

```flex
import "engine";
import "game";

fn main() {
    let e=engine_create(640,400,16,ENGINE_AUTO);
    if !e {return 1;}
    let player=engine_group(e,0);
    let fps=engine_fps_create(e);
    engine_fps_attach(fps,player,1650);

    let body=game_character(0,0,3500,220,1800);
    let solids=game_solids(1);
    game_solid(solids,-5000,-100,-5000,5000,0,5000);
    let target=engine_add(e,0,engine_box(e,800,800,800),engine_material(e,0xd18d56));
    engine_position(e,target,0,1650,0);

    // One example tick with W held. Reuse the direction buffer each tick.
    let direction=alloc(24);
    game_move_direction(direction,engine_fps_yaw(fps),1);
    game_walk(body,solids,game_x(direction)*50/1000000,game_z(direction)*50/1000000,0,3);
    engine_position(e,player,game_x(body),game_y(body),game_z(body));
    let ok=engine_render(e) && engine_pick(e,320,200)==target;
    engine_close(e);
    return !ok;
}
```

Use `engine_fps_look(fps,dyaw,dpitch)` for millidegree deltas from a
gamepad, replay or mouse. In this example the player node only translates,
so its local yaw is also the world heading. `game_move_direction` returns
a horizontal unit vector in millionths and normalizes diagonal input.
When the game rotates the player itself, pass that world heading to movement
and use only the extra local look angle on the camera. A positive camera
yaw turns right, equivalent to a **negative** Y rotation on the node.

An animated head can be the mount directly with `engine_fps_attach(fps,head,0)`.
For a game with no player node, call `engine_fps_player(fps,body,1650)` after
each update to copy the position. The SDK never retains a pointer to the
character. See [first-person controls](../libs/engine/README.md#first-person-controls)
for native and browser input, changing mounts and standalone walking.

## Spatial audio

The [point-source mixer](../libs/game/spatial-audio.flex) is included in `game` and in `sync-game` exports. You can also import `game/spatial-audio.flex` alone. One mixer produces one stereo perspective. Give spectators or split-screen recordings their own mixers. They can share immutable clips. There are no device calls or Wasm imports.

```flex
import "game";
fn main() {
    let mix=sa_create(24000,24);
    let wave=alloc(4800);
    // Example mono effect. A game can instead load sa_wav(data,bytes,-1).
    as_audio_init(24000);
    let i=0;
    while i<2400 {
        let value=as_sin(i*as_step(180))*as_decay(i,2400)/1800;
        store8(wave+i*2,value);store8(wave+i*2+1,value>>8);
        i=i+1;
    }
    let effect=sa_clip(wave,2400,24000,-1);
    let output=alloc(512*4);
    sa_listener(mix,0,1650,0,0);
    sa_room(mix,190,560);
    let voice=sa_play(mix,effect,2500,1200,-4000,800,1000,3);
    if !voice {return 1;}
    sa_occlude(mix,voice,350);
    sa_mix(mix,output,512);
    // Send 2048 bytes to the device and mix further blocks as needed.
    return 0;
}
```

- `sa_create(rate,capacity)` accepts 8–96 kHz and 1–128 concurrent sources. Allocate once. `sa_reset(m)` clears voices, room tails and the variation stream, invalidating old handles while retaining listener and room settings. Use it on discontinuities such as seeking or switching matches.
- `sa_clip(pcm,frames,rate,loop)` borrows mono signed 16-bit little-endian samples at 8–192 kHz. `sa_clip_init` takes an additional first argument for a caller-owned 32-byte descriptor. `sa_wav(data,bytes,loop)` validates a mono PCM16 RIFF/WAVE in memory. All return zero on invalid input. Keep the unmodified samples and descriptor alive until the last voice finishes. A loop point of -1 plays once. A frame index plays the attack once and loops from that index to the end. Use a seamless loop.
- `sa_listener(m,x,y,z,yaw)` uses millimetres and millidegrees. Y is up. At yaw zero the listener faces −Z, with +X on the right. At 90000 they face +X. Equal-power panning, a fractional delay at the far ear and high-frequency damping distinguish directions. This is stereo rendering without a measured HRTF.
- `sa_range(m,near,far)` sets the full-level distance and cutoff, defaulting to 2 m and 40 m. `sa_radius(m,id,mm)` broadens large sources and extends their full-level region. The distance includes height. `sa_room(m,wet,feedback)` controls a pair of damped, cross-fed delays. Defaults are dry. Wet level runs from 0 to 1000 and feedback from 0 to 900.
- `sa_play(m,clip,x,y,z,gain,speed,priority)` starts an independent voice, returning zero if out of range or rejected by the voice budget. Gain and playback speed use 1000 for unity. Gain is clamped to 0–4000 and speed to 125–4000. Higher priorities (0–255) win, then louder sources, then newer ones. Use `sa_duck(m,below,gain)` to lower all playing and new voices below a priority. Use a gain of 1000 to restore full level. `sa_random(m,n)` selects variations independently of the simulation or synthesizer RNG.
- `sa_update(m,id,x,y,z,gain,speed)` moves and retunes an existing voice. For moving sources `sa_doppler(m,x,y,z,vx,vy,vz)` gives a speed multiplier in thousandths from relative emitter velocity in mm/s. `sa_stop(m,id,fade_ms)` releases it. A zero fade retires the slot immediately with a short de-click tail. Old handles cannot alter reused slots. `sa_active(m)` counts voices. For each slot from 0 to `sa_capacity(m)-1`, `sa_handle(m,index)` gives the live handle or zero. `sa_voice(m,id)` returns a borrowed record beginning with XYZ, or zero. Read its location with `game_x/y/z` and retain only the handle between calls.
- `sa_blocker(m,id,solids,margin_mm)` returns the one-based index of the closest box intersecting the listener-to-source segment, or zero. Pass `game_solids` or the current `game_region` result. A small margin excludes endpoint contacts. Map the hit material to `sa_occlude(m,id,loss)`, from 0 for clear to 1000 for heavily muffled. Recheck moving sources and destructible geometry. Geometry checks run only when requested.
- `sa_mix(m,out,frames)` writes interleaved stereo PCM16LE. Reserve four bytes per frame. `sa_mix_over` adds an existing dry stereo buffer, useful for UI sounds. Both return the frame count and work in bounded blocks without allocations. Serialize changes and mixing on one thread. Use the same event timing and mix rate to reproduce the same PCM.

### Sound travel and attached emitters

Bind a mono clip to a world position once. A position can be a `game_vector`, the first three words of an entity, or a muzzle point maintained by an animation. Update the listener with `sa_listener` as usual. The mixer schedules the arrival, pans it and applies distance attenuation.

```flex
// During setup. Keep muzzle and shotClip alive for this emitter.
let gun=sa_emitter(mix,shotClip,muzzle,850,1000,5);

// Each time a shot leaves this barrel.
sa_emit(gun);

// Later, when the projectile collides. The contact can be reused immediately.
sa_emit_at(mix,impactClip,contact,650,1000,6);
```

Each emission copies the current XYZ. Turning the barrel leaves earlier sounds in place. If the listener moves, the mixer checks the new distance to each original point. A nearby impact can arrive before a distant shot. The sample clock advances only during `sa_mix` or `sa_mix_over`. Both split blocks at arrival times. Use `sa_play` for immediate feedback such as menus and local controls.

- The first `sa_emitter` sets up 128 pending events at 343,000 mm/s by default. To customize these values or use only temporary points, call `sa_propagation(mix,mm_per_second,capacity)` during setup. It takes 1–65,536 pending events. The capacity stays fixed. Speed can change when the queue is empty. `sa_sound_speed(mix)` reports the setting used for propagation and by the optional `sa_doppler` helper. `sa_range` controls the audible cutoff.
- `sa_emit(gun)` plays independent one-shots. For a looping clip, later emissions update the same voice at their respective arrivals. `sa_emit_stop(gun,fade_ms)` sends a stop from the current point. When a nearer loop command overtakes an older one, the newer command wins. `sa_emitter_voice(gun)` returns the latest live handle or zero.
- For a pulsed loop, call `sa_emit_for(gun,100,55)` on each shot. Each arrival renews the voice for 100 ms. When the pulses cease the voice fades for 55 ms. This keeps rapid bursts continuous across simulation ticks. Both durations accept 0–60,000 ms. Zero hold plays until the clip ends or a stop arrives.
- `sa_emit_at` accepts one-shot clips. The emit calls return one when queued or zero on rejection, including a full queue. `sa_pending(mix)` counts sounds still traveling. They compete for voices only upon arrival. Keep clips and emitter records alive through playback. `sa_reset` clears queued events and voices and retains the propagation settings.

See the [native and Wasm tests](../tests/game/spatial-audio.flex) for travel time, moving listeners, overlapping sources, cover, loop boundaries, release, clipping and streaming in irregular block sizes.

## Characters with different builds

Use the [human SDK](../libs/human/README.md) with a retained engine scene.
`human_controller(p)` borrows the character's fitted collision controller.
After a game tick call `human_drive(p,controller,yaw)` and advance the
animation with `human_step(p,dt_ms)`. For a held item use the group returned
by `human_bone(p,HUMAN_RIGHT_HAND)`. To follow the eyes call
`engine_fps_attach(fps,human_bone(p,HUMAN_EYE_MOUNT),0)`.

The optional [ragdoll bridge](../libs/human/ragdoll.flex) launches from the
current pose and fits the solver's links to the build. Use
`human_ragdoll_step` once per physics tick and `human_ragdoll_sample`
between ticks. See [Falling and standing up](../libs/human/README.md#falling-and-standing-up).

## Humanoid ragdolls

The [game adapter](../libs/game/ragdoll.flex) and [robotics tools](../libs/robotics/README.md) use the same [rigid-body solver](../libs/physics/README.md). A swept character drives a kinematic pelvis, reserving room to stand up. Ten dynamic links have cylindrical inertia and spherical contact pads. The spine, hips and shoulders have ball joints. The neck, elbows and knees have limited hinges.

Each 60 Hz tick rebuilds the links from the last two integer pose samples, then runs two 120 Hz physics steps. The [coordinate adapter](../libs/game/physics.flex) maps game millimetres to solver metres as `(x, -z, y)`, relative to the hip. The solved link rotations drive the mesh. A final contact check handles thin walls, rounding and the blend back to the animated pose. Each character has an independent solve against the current terrain and any submitted boxes. Two ragdolls do not collide directly.

### SetaScript actors

Import `"game/ragdoll"` in SetaScript and link the [platform adapter](../libs/game/ragdoll-platform.flex) with `--platform`. Run the [complete actor example](../examples/seta/ragdoll.seta) from a Flexscript checkout with a current compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
flexscript --platform libs/game/ragdoll-platform.flex examples/seta/ragdoll.seta -o /tmp/fall
/tmp/fall
```

In the example, `Dummy[0]` controls body 0. It launches, checks the airborne pose and blends back to standing. A script can also drive the [same API](../libs/game/ragdoll.seta) directly.

```seta
plugin demo.fall v1 {}
import "game/ragdoll"

fn main() -> i32 {
    if not ragdoll_world(1, 1) { return 1 }
    if not ragdoll_box(-10000, -100, -10000, 10000, 0, 10000) { return 2 }
    if not ragdoll_spawn(0, 0, 0, 0, 0, 1000) { return 3 }
    if not ragdoll_launch(0, 0, 182, -231) { return 4 }
    repeat(15) { if not ragdoll_step(0, 0) { return 5 } }
    return ragdoll_y(0, ragdoll_head()) > 1000 ? 0 : 6
}
```

- Allocate once per module. `ragdoll_world(count,boxes)` accepts 1–4096 bodies and 1–65536 solid boxes. IDs start at zero. Use `ragdoll_clear_boxes()` and `ragdoll_box(...)` to replace terrain between ticks. Positions and box corners are in millimetres, up to ±1,000,000,000 per axis. The low corner must be strictly below the high corner on all axes.
- `ragdoll_spawn(id,x,y,z,yaw,scale)` places the feet outside the solids. Yaw uses millidegrees. Scale accepts 100–4000, with 1000 giving a 1.8 m character. At 60 Hz the default gravity is 12 mm/tick². `ragdoll_limits(gravity,ceiling)` sets positive gravity up to 1000 and the maximum height of the feet.
- To customize a rig, set the shoulder and hip half-widths and limb lengths with `ragdoll_limbs`. Set individual local offsets with `ragdoll_rest_joint` in unscaled model millimetres relative to the feet, within ±4000. Call `ragdoll_pose(id)` to snap to this pose before a launch. Changing the rest pose alone changes the recovery target.
- `ragdoll_launch(id,vx,vy,vz)` sets velocity in mm/tick, up to ±10000 per axis. Launching again retains the current pose. `ragdoll_launch_spin(id,vx,vy,vz,spin)` scales the horizontal speed differences between the torso and limbs from 0 to 3000, with 1000 giving the default throw. The pelvis travels at the supplied speed. Call `ragdoll_step(id,recover)` exactly once per simulation tick after launch. A recovery weight of 0 leaves the joints loose. Ramp toward 1000 to stand up. The script decides how long the fall lasts and can change the facing with `ragdoll_face`.
- Use `ragdoll_x/y/z(id,joint)` with `ragdoll_pelvis()`, `ragdoll_chest()`, `ragdoll_head()`, or `ragdoll_elbow/hand/knee/foot(right)`. For example, `ragdoll_y(id,ragdoll_hand(false))` reads the left hand. Use `ragdoll_grounded` and `ragdoll_vy` to detect landings.
- `ragdoll_release(id)` frees a slot for reuse. Release it when the owning actor despawns. Invalid operations return false, and invalid position queries return zero. Use `ragdoll_live(id)` to distinguish a released slot from a point at the origin.

### Movable objects

For a standalone script, use `ragdoll_world_props(count,boxes,props)` to reserve up to 1024 movable boxes alongside the static world. Before a step, call `ragdoll_prop(x,y,z,radius,height,kg,vx,vy,vz)` for each nearby object. Supply the bottom centre, horizontal half-width, full height, integer mass in kg and velocity in mm/tick. A negative result indicates failure. On success save the returned zero-based index.

After a successful step read `ragdoll_prop_vx(index)`, `ragdoll_prop_vy(index)` and `ragdoll_prop_vz(index)` before staging more boxes. Apply the new velocities in the object's normal movement routine. This contact solve only exchanges momentum with the character. The object's controller handles gravity, terrain and translation. Resubmit objects for each step in a stable order and omit objects currently held by a player. A [SetaScript test](../tests/game/ragdoll.seta) demonstrates the full sequence.

### Flexscript hosts

Import `"game/ragdoll.flex"` for the native API. `game_ragdolls(count,solids)` borrows a `game_solids` set and preallocates body records and scratch space. Each world can be stepped independently. The simulation allocates nothing per tick. `game_ragdoll(world,id)` returns a slot pointer or zero for an invalid index.

```flex
import "game/ragdoll.flex";
fn main() {
    let s=game_solids(1);
    game_solid(s,-10000,-100,-10000,10000,0,10000);
    let w=game_ragdolls(1,s);let r=game_ragdoll(w,0);
    if !game_ragdoll_spawn(r,0,0,0,0,1000) {return 1;}
    if !game_ragdoll_launch(r,0,182,-231) {return 2;}
    if !game_ragdoll_step(w,0,0) {return 3;}
    return game_y(game_ragdoll_joint(r,2))<=0;
}
```

For a cosmetic fall, call `game_ragdoll_step_visual(w,id)` once per fixed tick after launch. The SetaScript equivalent is `ragdoll_step_visual(id)`. This path predicts free joint motion from the previous two poses, constrains the bones, and sweeps them against nearby static geometry. It keeps the same controller, collision bounds and pose sampling API. Queued props remain available for the next full step. Use a separate character and velocity words for a visual copy. Use `game_ragdoll_step` for recovering actors, motors, two-way physics or prop interaction.

For a game with existing controllers, call `game_ragdoll_attach(r,character,vx_address,vz_address,yaw,scale)` in place of spawn. These three borrowed addresses must stay valid through release. Use `game_ragdoll_rest(r)` to edit the local stance and `game_ragdoll_pose(r)` to apply it. Override individual current joint positions to match the character's animation before launching. The controller and velocity words receive the resulting movement directly.

Use `game_ragdolls_with_props(count,solids,props)` and `game_ragdoll_prop(world,character,vx_address,vz_address,kg)` to borrow live objects until the next step finishes. The host can discard an unconsumed list with `game_ragdoll_clear_props(world)`. Bound scripts cannot create or edit the host's world or its box list.

To let actors operate on a host world, import `"game/ragdoll-platform"` in the Flexscript host, call `game_ragdoll_bind(world)` once and link that host with `--platform`. SetaScript uses the same slot IDs. World creation, limits, box editing and spawning remain with the host. A module exposes one bound world at a time.

The joint indices are pelvis, chest, head (0–2), left elbow, hand, knee, foot (3–6), then the corresponding right joints (7–10). `game_ragdoll_sample(out,r,t)` interpolates into a separate `game_ragdoll_pose_bytes()` buffer for drawing, from the previous sample at 0 to the current sample at 1000. `game_ragdoll_bounds(out,r)` writes two XYZ corners into 48 bytes for hit tests.

For deterministic checksums, the first `game_ragdoll_motion_bytes()` bytes contain both samples, yaw and initial hip height. The longer `game_ragdoll_state_bytes()` prefix also covers the tick count, scale, limb dimensions, rest pose and launch spin. Both exclude pointers. Include the controller, horizontal velocities and world settings separately.

The core `game` module runs without WebAssembly imports. The optional physics module declares the GPU library's host trap, so a Wasm host must supply a `flex.syscall` function. It can throw on every call, as in the [Wasm tests](../tests/game/wasm.js). A simulation never invokes it. The restricted VM uses software floating point. For complete falls use a native build or give the VM a larger fuel and time budget as in the [game suite](../tests/game/suite.flex).

## Draw a scene

`game_scene(max_triangles)` allocates an append-only vertex buffer. Build static geometry with `game_triangle`, `game_quad` and `game_box`, then call `game_scene_mark`. At each frame `game_scene_reset` rewinds to the mark. Append animated geometry, record the shadow-casting vertex count, and append any additional receivers. Check `game_scene_ok` before submitting. Capacity overflow and coordinates outside signed 16-bit range reject the batch. Degenerate triangles are skipped.

Each vertex contains three signed 16-bit local coordinates, three normalized signed 16-bit normal components and four normalized colour bytes. The colour argument is `0xAARRGGBB`. The shader normalizes the interpolated normal and owns the meaning of alpha. Use a local frame for larger scenes.

- Import `game/native.flex` for the native adapter. Use `render_open` or `render_open_headless`, then `game_renderer` with the application's surface and depth shaders. Submit via `game_draw` and present with `render_finish`. Close the game renderer before the render device.
- Import `game/web.flex` alongside `game` for Wasm camera math. The WebGL 2 adapter in `libs/game/web.js` accepts the same vertex bytes and uniform blocks. The game module instantiates without host imports.
- A `game_view` wraps the shared `render_view` struct (`libs/render/view.flex`) with a 64-byte view-projection matrix at the front. `game_ortho` configures a Y-up orthographic view from centre, forward direction in millionths, half-width, half-height and half-depth; `game_perspective` configures a perspective look-at view; `game_project` and `game_unproject_ray` project 3D points and unproject screen rays across both projection modes; and `game_orbit` creates a Y-up `render_orbit` camera controller. Bind the view matrix at 0, the light matrix at 1 and the shadow depth texture at 2.
- `render/sun.flex` contains the cascade profiles. For sky rendering, `render/shaders/atmosphere-weather.seta` adds a 48-byte weather block at binding 3. The original clear-sky stage remains available without the extra binding.

## Stream larger scenes

Import `render/geometry.flex` separately. The optional geometry routines use a single reusable workspace per module instance. Use independent instances for concurrent workers. Callers must supply valid pointers and sized buffers.

1. `mp_index(data,count)` indexes 1–131072 triangles with sixteen 64-bit words per record. Up to 4096 records stay in source order in one direct job. Larger inputs split spatially into pages of at most 512 triangles. The caller locks shared page edges before simplifying independently.
2. `mcb_build(soup,count)` clusters up to 4096 triangles. Each triangle has nine coordinate words and a colour or class word. Supply validated input within the documented coordinate bounds. The builder writes three representations per patch to shared scratch. Each 72-byte metadata entry has first triangle, count, conservative error and six bound words. Copy results before the next build.
3. `bt_build` stages a 3×3 column-major matrix in millionths and a translation. Publish the stage only on success. Use `bt_bounds` for outward-rounded bounds and `hg_project_at` for projected error in thousandths of a pixel. `hg_level` selects the coarsest acceptable level. `hg_validate_tree` checks links and conservative coverage in a caller-sized binary hierarchy.
4. Configure `gp_config` before first use (1–2048 slots). Call `gp_begin` per frame and `gp_admit(key,count)` for a nonnegative immutable page key and 1–128 triangles. A negative slot means unavailable. A ready page can be drawn. For a new pending page, carry `gp_ticket(slot)` through upload and use `gp_complete` or `gp_cancel`. Retain and release tickets for work crossing frames. Group eviction uses `gp_forget_group(owner,stride)`. Keep coarse geometry drawable until replacements are ready.
5. `mro_axis(resource,normalization,eye)` returns a scratch record for a camera-relative origin. Copy high, low, anchor and anchor-minus-eye before the next call. The first two plus the fourth equal resource + normalization − eye. The application supplies its surface, collision, ownership and projection rules.

## Gameplay recording and replay

`game` includes [replay.flex](../libs/game/replay.flex) with no OS, GUI or syscall imports, so native and Wasm games share the same deterministic `"FXRP"` v1 binary container, playback transport and detached spectator camera.

- **Scaled clock**: `game_advance_scaled(clock, now_us, scale_milli)` advances a `game_clock` at `scale_milli / 1000` speed (`250` for `0.25x`, `1000` for `1x`, `4000` for `4x`). Passing `0` pauses and preserves sub-tick `game_clock_alpha` for frozen frames. `game_clock_set_alpha` sets that fraction directly.
- **Record**: `game_replay_recorder(protocol, hz, header, header_bytes, capacity)` allocates a growable container holding a 64-byte header, the game's padded match header, and per-tick records. Append each simulation tick with `game_replay_write(rec, payload, payload_bytes, flags, checksum)` using `GAME_REPLAY_CHECK` to store a checksum and `GAME_REPLAY_EVENT` for bookmarks. Read the finished bytes with `game_replay_bytes`, `game_replay_size`, `game_replay_recorded` and `game_replay_ok`.
- **Replay and seek**: `game_replay_open(buf, size, expected_protocol)` verifies every record bound and builds an O(1) tick-offset table. Inspect metadata with `game_replay_protocol`, `game_replay_hz`, `game_replay_header`, `game_replay_header_bytes`, `game_replay_ticks` and `game_replay_final_checksum`. Read any tick via `game_replay_tick_bytes`, `game_replay_tick_flags`, `game_replay_tick_data`, `game_replay_tick_has_check` and `game_replay_tick_checksum`.
- **Transport**: `game_replay_advance(player, now_us)` drives playback across speeds `0.1x`–`8x` (`game_replay_set_speed` indices `0..6`, `game_replay_speed_milli`), pause (`game_replay_toggle_pause` / `game_replay_set_paused`), single-tick stepping (`game_replay_step`), and smooth sub-tick interpolation (`game_replay_alpha`). Call `game_replay_commit` after applying each tick. `game_replay_seek_plan(player, target)` returns `0` (already there), `1` (reset to tick 0 and replay forward) or `2` (fast-forward from current cursor).
- **Spectator free-cam**: `game_freecam(x, y, z, yaw, pitch, speed)` creates a detached 6DoF camera driven in real time (even while paused) via `game_freecam_move(cam, now_us, move_mask, up_down, speed_scale_milli)`, `game_freecam_look(cam, dyaw, dpitch)`, `game_freecam_set`, `game_freecam_reset_time` and `game_freecam_target(cam, out, dist)`.

## Breakable structures

For an object that breaks into irregular convex pieces, see the
[destruction guide](../libs/game/destruction/README.md). The optional
`game/destruction.flex` module includes seeded cuts, rigid debris, ground
contacts, craters, travelling ground waves and impact events for positional
audio. The [Impact scene](../examples/render/impact-scene.flex) uses it with
the retained renderer. It can coexist with the structural lattice below.

Import `game/fracture.flex` separately. Create a fixed lattice with `fracture_grid(width,height,depth)`. Each axis accepts 1–256 cells with at most 1,048,576 cells in total. Check for a zero return on invalid dimensions. Call `fracture_at(grid,x,y,z)` to get an eight-byte cell or zero outside the grid. Set its material and lateral support loss with `fracture_set(cell,kind,loss)`. Kind 0 clears a cell and loss 255 marks non-supporting fill.

`fracture_damage(cell,amount)` returns true only when an occupied cell is destroyed. After edits, `fracture_solve(grid)` computes remaining support from the bottom layer upward and returns the number of detached cells. The game decides when and how to animate their collapse. The model approximates support for interactive play.

### Make several cells share a support

Use `fracture_member(capacity,strength,warning_ticks)` to give a column or beam one reserve across several cells. Attach each occupied cell once with `fracture_attach(member,cell)`. The member stores references, so keep its grid alive while it is in use. `fracture_member_site(member,i)` returns the cell at zero-based index `i` or zero past the end.

Call `fracture_weaken(member,amount,tick)` once per impact on the member, even if a blast touches several cells. It returns the amount spent. `fracture_reserve_left(member)` reaches zero on the last hit. The cells still carry their load until the release tick. `fracture_deadline(member)` returns that tick, −1 while intact or −2 after release.

Call `fracture_release(member,tick)` on each simulation tick after applying damage. It breaks all attached cells once the deadline arrives and returns the number broken. After releasing all members due on this tick, run `fracture_solve(grid)` or `fracture_solve_shapes(shapes)` to find newly unsupported parts. At level reset, `fracture_rearm(member)` clears the references and restores the reserve. Rebuild the grid and attach the new cells before using it again.

### Cut a hole through a part

Import `game/fracture-volume.flex` for collision and support, or `game/fracture-mesh.flex` to include rendering. Each cell has its own world bounds, so a thin balcony, a tall post and a thick wall can use the same brush. Sweep one stroke through the bounds of every affected cell to cut across joints. This example bores a tapered channel through a slab 240 mm thick.

```flex
import "game/fracture-mesh.flex";
fn main() {
    let g=fracture_grid(1,1,1);
    let f=fracture_shapes(g,1);
    let c=fracture_at(g,0,0,0);
    fracture_set(c,1,20);
    let b=fracture_brush();
    fracture_stroke(b,400,320,500,570,-80,500,310,175,35,73);
    let removed=fracture_cut(f,c,b,0,0,0,1000,240,1000);
    if removed<=0 {return 1;}
    let tmp=alloc(64);
    fracture_prune(f,c,tmp);
    if fracture_solve_shapes(f) {return 2;}
    let m=fracture_shape(f,c);
    let boxes=game_solids(fracture_box_count(m,tmp));
    if !fracture_solids(boxes,m,tmp,0,0,0,1000,240,1000) {return 3;}
    let scene=game_scene(fracture_triangles(m));
    return !fracture_mesh(scene,fracture_mesher(),m,0,0,0,1000,240,1000,1,
        0x02878a94,0x314b4150,0x319c8a78);
}
```

In a game, allocate the field, brush and scratch buffers once and reuse them across hits. The second argument to `fracture_shapes` limits the number of simultaneously damaged cells. Budget eight bytes per grid cell and 128 per reserved slot, plus a 32-byte header. An intact cell has a null shape. The first successful cut gives it an 8 × 8 × 8 occupancy mask. Check cell material separately. A mask with zero remaining volume still occupies a slot until you remove it.

- `fracture_stroke` takes two XYZ positions, start and end radii, roughness from 0 to 50 percent and an integer seed. Equal endpoints make a spherical cut. Use the same seed and world coordinates across adjoining pieces. Bounds must span at least eight units on each axis. `fracture_cut` returns the number of samples removed, zero for a miss or repeated cut, and −1 for invalid bounds, an unrelated cell or a full pool. Errors leave the shape unchanged. `fracture_origin(brush)` points to the centroid of the last successful cut.
- `fracture_excavate` also removes material above the stroke. Use it for open ground. `fracture_height(mask,x,z)` gives the top surviving height in eighths of the part. `fracture_filled(mask,x,y,z)` samples one position with indices 0–7. `fracture_remaining(mask)` ranges from 0 to 512.
- `fracture_prune` drops disconnected material within a cell and returns the amount lost. Then `fracture_solve_shapes` propagates support through overlapping face samples. Neighbouring structural cells should have matching face extents. A zero support byte at `cell+3` means the game can detach that piece. Call `fracture_forget(field,cell)` when removing or replacing it. `fracture_reset(field)` clears all detail while preserving the underlying grid.
- `fracture_solids` appends non-overlapping collision boxes and restores the original count if the list fills up. It and `fracture_box_count` use 64 bytes of scratch. `fracture_mesh` takes the same bounds, a divisor for scene coordinates, then colours for the exterior, exposed interior and chipped rim. Render intact pieces with their original models. `fracture_patch` and `fracture_clipper()` clip convex trim against surviving rectangles on a face.

For large collision lists, import `game/spatial.flex`. Build an index with `game_spatial(solids,width,bin_size,limit)` and call `game_spatial_build(index)` after every batch of changes. Query `game_region(index,x0,z0,x1,z1)` with the full swept footprint. The result is a temporary solid list valid until the next query on that index. Large or crowded queries return the original list. Use `game_region_id(index,result,i)` to recover the original index, including when resolving equal-distance hits.

## Verification and provenance

Run `flexscript scripts/test-game.flex` from the Flexscript repository with a current compiler, OpenSSL 3 and Bun. The suite verifies standalone snapshots, compiles the weather shader for GLSL, GLSL ES and WGSL, and runs the engine and ragdoll tests on native and Wasm. It also runs the SetaScript binding tests in the restricted VM.

The timing, movement key mapping, snapshot framing, audio DSP, retained geometry, atmosphere weather stage and camera-relative arithmetic were extracted from Setaworld at revision `38006b0e448028a51cbbd27ed345d69ffe90115c`. The character controller and compact scene API are independent of Setaworld. The engine sources live in Flexscript. Applications that pin the portable subset can run `flexscript scripts/sync-game.flex PLATFORM-DIRECTORY` and repeat with `--check` to verify exact source bytes and the SHA-256 manifest. This is a maintainer operation outside the game build.
