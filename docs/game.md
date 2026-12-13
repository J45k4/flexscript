# Flexscript game engine

The installed `game` library provides fixed-step simulation, player input, kinematic collision, triangle batches, audio processing and authority packet helpers. It has no graphics, filesystem, network or game asset dependency. Native and browser applications can use the same Flexscript world and SetaScript materials.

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
- Place the character outside the solids. `game_walk` sweeps X, Z and Y against static boxes, with sliding and a grounded jump impulse. Use positive gravity. The controller handles thin walls and ceilings. The separate `physics` library supports rigid bodies.
- `game_authority_batch` admits a bounded number of ticks when the previous job has completed. `game_snapshot_bytes` and `game_snapshot_payload` check a marker/value pair per tick, opaque payload words, and a final marker/revision pair. Check received byte counts against owned buffer capacity first. The game validates the snapshot contents before copying an accepted baseline with `game_copy_snapshot`. Transport, tick ordering and gameplay validation belong to the application.
- Call `as_audio_init(rate)` before using the Q15 oscillators, envelopes and filters. `as_mix_channel` mixes three buses with gain in thousandths and applies a soft limiter. `as_stereo_s16` writes four little-endian bytes. Synthesizer rate, oscillator table and noise seed are module-wide.

## Draw a scene

`game_scene(max_triangles)` allocates an append-only vertex buffer. Build static geometry with `game_triangle`, `game_quad` and `game_box`, then call `game_scene_mark`. At each frame `game_scene_reset` rewinds to the mark. Append animated geometry, record the shadow-casting vertex count, and append any additional receivers. Check `game_scene_ok` before submitting. Capacity overflow and coordinates outside signed 16-bit range reject the batch. Degenerate triangles are skipped.

Each vertex contains three signed 16-bit local coordinates, three normalized signed 16-bit normal components and four normalized colour bytes. The colour argument is `0xAARRGGBB`. The shader normalizes the interpolated normal and owns the meaning of alpha. Use a local frame for larger scenes.

- Import `game/native.flex` for the native adapter. Use `render_open` or `render_open_headless`, then `game_renderer` with the application's surface and depth shaders. Submit via `game_draw` and present with `render_finish`. Close the game renderer before the render device.
- Import `game/web.flex` alongside `game` for Wasm camera math. The WebGL 2 adapter in `libs/game/web.js` accepts the same vertex bytes and uniform blocks. The game module instantiates without host imports.
- A `game_view` has a 64-byte matrix at the front. `game_ortho` accepts the centre, forward direction in millionths, half-width, half-height and half-depth. Bind the view matrix at 0, the light matrix at 1 and the shadow depth texture at 2.
- `render/sun.flex` contains the cascade profiles. For sky rendering, `render/shaders/atmosphere-weather.seta` adds a 48-byte weather block at binding 3. The original clear-sky stage remains available without the extra binding.

## Stream larger scenes

Import `render/geometry.flex` separately. The optional geometry routines use a single reusable workspace per module instance. Use independent instances for concurrent workers. Callers must supply valid pointers and sized buffers.

1. `mp_index(data,count)` indexes 1–131072 triangles with sixteen 64-bit words per record. Up to 4096 records stay in source order in one direct job. Larger inputs split spatially into pages of at most 512 triangles. The caller locks shared page edges before simplifying independently.
2. `mcb_build(soup,count)` clusters up to 4096 triangles. Each triangle has nine coordinate words and a colour or class word. Supply validated input within the documented coordinate bounds. The builder writes three representations per patch to shared scratch. Each 72-byte metadata entry has first triangle, count, conservative error and six bound words. Copy results before the next build.
3. `bt_build` stages a 3×3 column-major matrix in millionths and a translation. Publish the stage only on success. Use `bt_bounds` for outward-rounded bounds and `hg_project_at` for projected error in thousandths of a pixel. `hg_level` selects the coarsest acceptable level. `hg_validate_tree` checks links and conservative coverage in a caller-sized binary hierarchy.
4. Configure `gp_config` before first use (1–2048 slots). Call `gp_begin` per frame and `gp_admit(key,count)` for a nonnegative immutable page key and 1–128 triangles. A negative slot means unavailable. A ready page can be drawn. For a new pending page, carry `gp_ticket(slot)` through upload and use `gp_complete` or `gp_cancel`. Retain and release tickets for work crossing frames. Group eviction uses `gp_forget_group(owner,stride)`. Keep coarse geometry drawable until replacements are ready.
5. `mro_axis(resource,normalization,eye)` returns a scratch record for a camera-relative origin. Copy high, low, anchor and anchor-minus-eye before the next call. The first two plus the fourth equal resource + normalization − eye. The application supplies its surface, collision, ownership and projection rules.

## Breakable structures

Import `game/fracture.flex` separately. Create a fixed lattice with `fracture_grid(width,height,depth)`. Each axis accepts 1–256 cells with at most 1,048,576 cells in total. Check for a zero return on invalid dimensions. Call `fracture_at(grid,x,y,z)` to get an eight-byte cell or zero outside the grid. Set its material and lateral support loss with `fracture_set(cell,kind,loss)`. Kind 0 clears a cell and loss 255 marks non-supporting fill.

`fracture_damage(cell,amount)` returns true only when an occupied cell is destroyed. After edits, `fracture_solve(grid)` computes remaining support from the bottom layer upward and returns the number of detached cells. The game decides when and how to animate their collapse. The model approximates support for interactive play.

## Verification and provenance

Run `flexscript scripts/test-game.flex` from the Flexscript repository with a current compiler, OpenSSL 3 and Bun. The suite verifies standalone snapshots, compiles the weather shader for GLSL, GLSL ES and WGSL, and runs the same engine tests on native and Wasm.

The timing, movement key mapping, snapshot framing, audio DSP, retained geometry, atmosphere weather stage and camera-relative arithmetic were extracted from Setaworld at revision `38006b0e448028a51cbbd27ed345d69ffe90115c`. The character controller and compact scene API are independent of Setaworld. The engine sources live in Flexscript. Applications that pin the portable subset can run `flexscript scripts/sync-game.flex PLATFORM-DIRECTORY` and repeat with `--check` to verify exact source bytes and the SHA-256 manifest. This is a maintainer operation outside the game build.
