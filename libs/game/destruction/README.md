# Convex destruction

Use `import "game/destruction.flex";` for headless simulation. In a retained 3D
scene, import `"engine"` and `"engine/destruction.flex"`. The second import
includes the simulation. Native and WebAssembly builds use the same cuts,
contacts, terrain and 60 Hz simulation clock.

The [Impact example](../../../examples/render/impact-scene.flex) shows the
complete loop. Drag to orbit, detonate the object and watch the ground deform.
The browser starts muted. Sound can be enabled before detonation.

## Try it

Run these commands from the SDK root with a matching compiler on PATH.

```sh
mkdir -p build/render
export FLEXSCRIPT_LIB="$PWD/libs"
flexscript examples/render/impact.flex -o build/render/impact
build/render/impact --tick 52 --capture build/render/impact.png
flexscript examples/render/impact-page.flex -o build/render/impact-page
build/render/impact-page --compiler flexscript
```

Open `build/render/impact.html` directly. It embeds the simulation, canvas
adapter and shaders. The native executable writes a still at a chosen tick.

## A small headless example

The following simulation breaks a crate into up to eight pieces, throws
them upwards and runs for two seconds. Positive Y points up. Positions,
half extents and distances are millimetres. Mass is in kilograms. Set the
blast impulse in kg mm/s. Set a seed explicitly to reproduce a cut pattern.

```flex
import "game/destruction.flex";

fn main() {
    let ground=destruction_ground(64,-6400,-6400);
    let world=destruction_world(8,256,ground);
    let job=destruction_create(8);
    if !world || !destruction_begin_box(job,600,750,450,8,79) {return 1;}
    let ready=0;
    while !ready {ready=destruction_prepare(job,4);}
    if ready<0 {return 2;}
    let first=destruction_spawn_all(world,job,0,1100,0,400);
    if first<0 {return 3;}
    if !destruction_blast(world,0,0,0,3400,120000) {return 4;}
    let tick=0;
    while tick<120 {
        if !destruction_step(world) {return 5;}
        tick=tick+1;
    }
    return 0;
}
```

## Prepare the geometry

Each `destruction_create(capacity)` job owns its random stream, geometry
and scratch buffers. Capacity is 1–256 pieces. Choose a starting shape.

| Call | Shape |
| --- | --- |
| `destruction_begin_box(job,hx,hy,hz,target,seed)` | A centred box with half extents `hx,hy,hz` |
| `destruction_begin_profile(job,radii,samples,height,facets,least,most,seed)` | A solid of revolution about Y, with its bottom at zero. Supply 3–384 equally spaced 64-bit radii, zero at both ends and positive between. The convex envelope skips recesses. The facet count may be reduced to fit storage. |
| `destruction_begin(job,source,target,seed)` | A copy of a finished convex solid |

For a custom shape, start with `destruction_solid()`. Add local vertices
with `destruction_vertex(p,x,y,z)`. Vertex indices start at zero. For each
face call `destruction_begin_face(p,material)`, append each perimeter index
with `destruction_corner(p,face,index)`, then call `destruction_end_face(p,face)`.
Faces can use either winding. `destruction_finish(p)` returns six times
the volume in cubic millimetres, or zero on failure. Supply a closed convex
shell with shared indices. Local coordinates must be within ±200,000 mm.
Each solid has space for 384 vertices, 384 faces and 1,536 corners.
Use `destruction_solid_reset(p)` to rebuild it.

The begin calls return zero on failure. Run `destruction_prepare(job,budget)`
until it returns 1. Each call spends at most `budget` cut attempts or mass
integrations. Zero means more work remains. A negative result indicates
failure. Random planes slice the largest pieces first. Each cut closes
both halves. Tiny or nearly degenerate cuts can be skipped, so iterate
`destruction_count(job)` after preparation. Get individual solids with
`destruction_piece(job,i)`. Use material 0 on the original skin if the
renderer needs to distinguish it from generated cut faces.

## Run a world

`destruction_world(slots,contacts,ground)` reserves space for 1–512 bodies
and 1–65,536 contacts. Keep all source solids and completed jobs alive and
unchanged while their bodies exist. Each world borrows its ground. Use a
separate ground for an independent simulation.

- `destruction_spawn_all(world,job,x,y,z,kg)` distributes mass by volume,
  reserving one kilogram per piece. Supply at least the piece count and
  at most 100,000,000 kg. It returns the first occupied slot. **Zero is
  a valid slot.** Negative means failure.
- `destruction_spawn(world,solid,x,y,z,kg)` adds one measured solid.
  Both spawn calls take the original model origin. Each piece rotates
  about its own mass centre.
- `destruction_blast(world,x,y,z,reach,impulse)` applies an off-centre
  radial impulse with linear falloff and returns the number of bodies hit.
  `destruction_push(world,i,rx,ry,rz,jx,jy,jz)` takes a world-space lever
  arm from the centre and a directed impulse.
- Call `destruction_step(world)` once per 60 Hz tick. It advances the
  ground too. The solver uses two, four or eight substeps according to
  landing speed and possible contacts. Zero signals a failed step, for
  example insufficient contact capacity. The sleep count is available
  as `destruction_resting(world)`.
- `destruction_state(world,i)` begins with three 64-bit centre coordinates
  and a quaternion in x, y, z, w order in millionths. `destruction_shape`
  returns the associated solid. Body slots range from 0 to
  `destruction_bodies(world)-1`.
- `destruction_reset(world)` clears bodies, contacts, events and time.
  `destruction_ground_reset(ground)` independently restores a flat surface
  and cancels pending excavations. Reuse these allocations between rounds.
  The simulation allocates its fixed buffers at construction.

For attachments, shields or a scripted rupture front, follow the staged
loop in [simulation.flex](simulation.flex). The [pair iterator](steps.flex)
lets the game release a supported object before the impulse transfers.
The solver reserves body zero for terrain. Its body IDs are one greater
than the corresponding fragment slots. Keep the high-level and staged
loops separate so each tick advances exactly once.

## Deform the ground and route impacts

`destruction_ground(cells,x0,z0)` creates a square patch starting at the
minimum X and Z. Choose a multiple of 32 from 32 to 1,024. The permanent
surface uses 200 mm cells. Waves propagate on a separate 1,600 mm grid.
The surface outside the patch stays at Y=0. This is a height field, so
overhangs and tunnels need separate geometry.

| Operation | Effect |
| --- | --- |
| `destruction_crater(g,x,z,radius,depth,serial)` | Make a permanent projectile dent with a raised rim. Supply a reproducible strike number. |
| `destruction_gouge(g,x,z,radius,depth,dx,dz,serial)` | Dig a furrow in the direction of sliding debris. |
| `destruction_kick(g,x,z,spread,speed)` | Inject a downward velocity in mm/s. Sample `destruction_offset` and `destruction_velocity` for player footing and camera motion. |
| `destruction_pit(radius,depth)` | Allocate a reusable charge. Start with `destruction_excavate(pit,g,x,z)` at tick zero. Call `destruction_excavate_step(pit,elapsed)` for ticks 1 through 19. |
| `destruction_height(g,x,z)` | Sample permanent soil plus displacement. `destruction_soil(g,x,z)` returns only the permanent height. |

For a standalone ground, call `destruction_step_ground(g)` at 60 Hz.
In a world, hard landings already dent the patch and launch waves. The
amount of work at the contacts, plate size and sideways speed determine
the shape of the dent. Soil compaction and fracture thresholds are game
approximations. The model uses rigid fragments after each cut.

Read each impact before the next step or reset. The first three fields
are the original contact position. The spatial mixer copies the point at
emission, so a delayed sound stays at the landing site.

```flex
fn emit_impacts(world,mixer,clip) {
    let i=0;
    while i<destruction_events(world) {
        let hit=destruction_event(world,i);
        sa_emit_at(mixer,clip,hit,destruction_impact_strength(hit),1000,3);
        i=i+1;
    }
}
```

Set `sa_propagation(mixer,343000,128)` once for sound at 343 m/s, update
the listener, and mix 400 stereo frames per tick at 24 kHz. See
[spatial audio](../../../docs/game.md#spatial-audio). For splashes or camera
effects use `destruction_impact_energy(hit)` in joules and the
`destruction_impact_radius` and `destruction_impact_depth` in mm.

## Display the simulation

Create one `engine_add_fragment(e,world,i,material)` node per occupied
slot. Save each handle. After the simulation ticks for a frame, call
`engine_update_fragment(e,node,world,i)` once per node. The same geometry
stays resident as the pose changes. A different cut pattern needs new
meshes. Static mesh assets remain allocated for the engine lifetime.

Create terrain with `engine_ground_tile(e,g,tx,tz,material)`. Each tile
spans 32×32 cells, or 6.4 m square. Both indices start at zero. When
`destruction_ground_version(g)` or `destruction_wave_version(g)` changes,
call `engine_update_ground_tile(e,node,g,tx,tz)` for the affected tiles,
including neighbours along a changing seam. The renderer reuses mesh
storage and skips unchanged uploads. For a custom GPU terrain path, use
`destruction_heights`, `destruction_first_row` and `destruction_rows`.
Call `destruction_uploaded(g)` after consuming the dirty rows.
