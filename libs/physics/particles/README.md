# Adaptive grains and free-surface liquid

[particles.flex](particles.flex) advances a three-dimensional CPU simulation
in ordinary Flexscript. Grains, liquid parcels and rigid spheres share a
multilevel spatial hash and a contact solver. Each refined parcel becomes
eight independently moving simulation particles. Rendering is optional.

Run `tests/particles/run.sh -v` from the repository root. The script uses
`build/flexscript-rt` and places every executable under `build/particles-test`.
The tests need no graphics context or device. They compare the multilevel
search to exhaustive pairs, check physical invariants, exercise the rigid
bridge and verify paired mesh edges at 13 times in a liquid release.

## First simulation

Physical quantities are **binary64 words** in metres, kilograms and seconds.
Use `part_i(n)` and `part_ratio(num,den)` for them. Integer zero also encodes
floating-point zero. Counts, masks, IDs and the demo clock are ordinary
integers. The examples use +Y up, matching the scene library.

```flex
import "libs/physics/particles/particles.flex";

fn main() {
    let w=part_world(64,2048);
    if !w { return 1; }
    part_gravity(w,0,part_ratio(-981,100),0);
    let floor=part_plane(w,0,part_one(),0,0);
    let p=part_grain(w,0,part_one(),0,part_ratio(1,20),part_ratio(1,2));
    part_velocity(p,part_one(),0,0);
    part_focus(w,part_ratio(1,2),0,0,part_ratio(1,4),part_ratio(2,5),1);
    let steps=part_advance(w,part_one());
    let impulseY=load64(part_reaction(floor)+8);
    let ok=steps>0 && f64_lt(impulseY,0);
    part_close(w);
    return !ok;
}
```

[demo.flex](demo.flex) supplies two repeatable shots. `part_demo_sand()`
pours gravel over a rounded deflector and refines around impact.
`part_demo_water()` releases a column into an open channel with an obstacle.
Both return normal worlds. `part_demo_step(w,ms)` takes an elapsed integer
number of milliseconds and returns 1 on success. Its one-millisecond clock
keeps replay independent of frame grouping. See the [film and scene
checks](../../../tests/particles/demo.flex) for a complete sphere export.

## World and material API

Constructors and setters return a handle on success or zero on failure.
Check allocations and additions. A world owns its particles, planes,
search storage and scratch. Serialize operations on a given world.
Independent worlds share no mutable state.

| Call | Meaning |
| --- | --- |
| `part_world(cap,pairs)` | Reserve 1–1,000,000 live particles and 0–32,000,000 neighbour pairs. No allocations occur while stepping. |
| `part_close(w)` | Release a native Linux world created by `part_world`. |
| `part_world_bytes(cap,pairs)`, `part_world_init(ptr,bytes,cap,pairs)` | Use a caller-owned arena. Release it yourself. Internal pointers require a stable address. |
| `part_gravity(w,x,y,z)` | Uniform acceleration. The default is zero. |
| `part_grain(w,x,y,z,r,m)` | Add a spherical parcel with positive radius and mass. For material density ρ use mass `4πρr³/3`. |
| `part_liquid(w,x,y,z,r)` | Add a liquid sample of rest spacing `2r`, mass `ρ₀(2r)³`. |
| `part_rigid(w,x,y,z,r,m)` | Add an unsplittable rigid sphere. Positive mass gives dynamic response. Zero mass prescribes motion and collects reactions. |
| `part_plane(w,nx,ny,nz,offset)` | Add one of 16 translating half-spaces. The allowed side satisfies `unit(n) · x >= offset` at creation. |
| `part_velocity(p,x,y,z)`, `part_spin(p,x,y,z)` | Set linear velocity in m/s or spin in rad/s. Planes support translation, including conveyor motion. |
| `part_surface(p,static,sliding,rolling,bounce)` | Set nonnegative coefficients with sliding ≤ static and restitution ≤ 1. Defaults for solids are 0.6, 0.45, 0.1 and 0.1. Liquid defaults to slip and zero restitution. |
| `part_tag(p,id)` | Assign a render material in 1–65535. Default 1. |
| `part_settings(w,sweeps,cutoff,maxDt)` | Set 1–64 contact sweeps, a restitution cutoff in m/s and the automatic step ceiling. Defaults are 4, 0.1 and 1/240 s. |
| `part_fluid(w,rho,sound,viscosity,cohesion)` | Set rest density, sound speed, kinematic viscosity and an optional cohesion scale. Defaults are 1000 kg/m³, 20 m/s, 10⁻⁶ m²/s and 0 N/m. Set density before adding liquid. |

`part_count(w)` and `part_at(w,i)` enumerate the live leaves in deterministic
order, including rigid spheres. `part_root_count(w)` and `part_root(w,i)`
refer to the original records, which remain allocated even while dormant.
Indices start at zero. Read the position vector at `p`, velocity at `p+24`
and spin at `p+48`. Each vector holds three successive binary64 words.
Use `part_kind(p)` for the type mask, 1 grain, 2 liquid, 4 rigid or 8 plane.
The other accessors include `part_mass`, `part_radius`, `part_material`,
`part_level`, `part_id`, `part_parent`, `part_child(p,i)` and `part_live`.
Apply motion and material edits to live leaves. Dormant roots hold their
pre-split state. Reacquire child pointers after adaptation because merged
storage is recycled. A newly allocated child receives a fresh serial.

## Stepping and conservation

- `part_step(w,dt)` advances one caller-sized positive step and returns 1
  on success. Choose a stable timestep when driving this API directly.
- `part_tick(w,remaining)` adapts, computes a substep and returns the
  binary64 seconds consumed, or zero on failure. `part_suggest_dt(w,limit)`
  gives the estimate for the current leaves. It limits free flight, gravity,
  acoustic travel, viscosity and capillary motion.
- `part_advance(w,seconds)` integrates a nonnegative interval and returns
  the number of ticks, or −1 on failure. Read `part_time(w)` and
  `part_ticks(w)`. Different timestep sequences can change contact order.
- `part_total_mass(w)`, `part_volume(w)`, `part_kinetic(w)` and
  `part_unresolved(w)` measure the dynamic leaves. `part_center(w,out)`,
  `part_momentum(w,out)` and `part_angular(w,out)` write three words to a
  separate 24-byte buffer. Angular momentum includes spin about each
  centre and orbital momentum about the world origin.

Each step computes liquid pressure and velocity impulses, then kicks
velocity with gravity and drifts position. Ordered sweeps rebuild contacts,
project overlap in inverse-mass proportion and resolve closing velocity.
The contact law mixes surface coefficients by geometric mean. It applies
a normal restitution impulse, a sticking impulse within the static friction
cone or a sliding impulse at the kinetic limit, and a bounded rolling
couple. Tangential effective mass includes both solid-sphere inertias
`2mr²/5`. Contact position repair preserves the centre of mass and adds
no kinetic velocity. It can change orbital angular momentum for a finite
overlap. Reduce the timestep and raise the sweep count for deep stacks.
Contacts are discrete and very fast or strongly accelerated bodies can tunnel.

### Changing simulation resolution

`part_focus(w,x,y,z,inner,outer,depth)` refines grain and liquid centres
inside a sphere. Use `outer >= inner` and a target depth of 0–6.
`part_follow(w,rigidSphere,inner,outer,depth)` moves the focus with a rigid
root in the same world. The outer radius introduces hysteresis.
`part_adapt(w)` runs immediately and returns the number of split and merge
events, or −1 on failure. Stepping calls it automatically. `part_freeze(w)`
keeps the existing tree and disables further changes. Depth zero requests
coarsening everywhere.

A split puts eight children at component offsets ±R/2 with mass M/8 and
radius R/2. Their combined inertia, including orbital motion, is 3/2 of
the original inertia. Giving them 2/3 of the original spin and the
corresponding rigid velocity field preserves angular momentum. A passive
energy reserve carries the kinetic difference. Recombination uses the
centre of mass, mean velocity and total angular momentum. Kinetic energy
plus the reserve is conserved by changes in resolution, up to roundoff.
The reserve supplies no pressure or heat.

Only complete sibling groups with matching materials may merge. All
centres must fit within 1.25 parent radii of the group centre. The children
and their centre must be outside the outer band unless the requested depth
has decreased below their level. `part_merge_speed(w,v)` optionally limits
the speed of each child relative to the group mean. Zero disables the
speed gate. If the parent's spin would require more energy than the group
has, the group stays resolved. Dispersed spray can therefore retain detail
after leaving the focus. A split needs seven free slots and happens in full
or is deferred. Read the cumulative `part_splits`, `part_merges` and
`part_deferred` counters. Refining a gravel parcel changes its contact
geometry. Use a rigid sphere for an indivisible object.

### Liquid model

[liquid.flex](liquid.flex) implements weakly compressible SPH with a
normalized cubic B-spline, smoothing length `h = rᵢ + rⱼ` and support `2h`.
Pressure is `c² max(ρ − ρ₀, 0)`, allowing a free surface. A repulsive core
below half spacing separates coincident samples. An optional short-range
attraction approximates cohesion. Velocity diffusion damps relative radial
motion and is capped at pairwise equilibrium. Opposite central impulses
preserve linear and angular momentum.

At size ratios of at least two, the larger parcel is sampled through
virtual octants down to comparable size or six levels. The same averaged
kernel weights both density sums. Its radial derivative drives pressure.
This prevents a refinement-induced pressure spike in a resting cubic
lattice. Real simulation children still advance independently. Read
`part_density(p)` and `part_pressure(p)` for the last pre-drift sample,
or call `part_sample_density(w)` after a step to refresh both fields.

This is a visual effects model. Compressibility, finite support near walls
and the ordered viscosity update affect the result. Walls and grains couple
through sphere contact. There are no boundary ghost samples, calibrated
surface tension, wetting model or incompressibility solve.

## Rigid and sampled boundaries

`part_reaction(p)` and `part_torque(p)` point to the cumulative contact
impulse in N·s and angular impulse about the sample centre in N·m·s.
A plane uses its translating reference point, initially `offset * unit(n)`.
Consume both with `part_clear_reaction(p)`. For an average force or torque
divide by the sampled time. `part_contacts(w)` counts contact visits over
all sweeps, including resting touches.

[rigid.flex](rigid.flex) optionally bridges the existing binary32 rigid
solver. Create a sample with `part_ph_sample(w,rigidWorld,bodyID,x,y,z,r)`.
Offset and radius are binary64 in body space. The particle world borrows
the rigid body. Keep it alive and align both worlds' axes and gravity.
The existing rigid engine defaults to Z up.

1. Call `part_ph_pull(w,sample)` for each sphere to update its world-space
   centre, point velocity and spin.
2. Run one short particle tick.
3. Call `part_ph_push(w,sample)` to apply the reaction, including both the
   centre's moment arm and the surface couple, then clear the sample.
4. Advance the rigid solver over the same interval and repeat.

This exchange treats the sampled body as prescribed during the particle
tick. Use short intervals and a sufficiently heavy external body. For
simultaneous finite-mass response use `part_rigid` directly. The
[bridge tests](../../../tests/particles/rigid.flex) exercise both recoil
and an off-centre attachment.

## Search bounds and failures

The [grid](grid.flex) stores exact signed cell coordinates in up to 32
aligned size bands. Each occupied cell checks itself and 13 forward cells
in its own band, plus the 27 cells around its location in each occupied
coarser band. Contact and liquid searches use separate support widths.
Hash collisions resolve by linear probing with a hard 256-probe bound.
Dense cells can still have quadratic work, bounded by the candidate limit.

`part_neighbors(w,mode)` returns the number of touching sphere pairs
(mode 0) or liquid support pairs (mode 1), or −1 on failure.
`part_pair(w,i)` points to two particle pointers until the next search
or adaptation. `part_candidates(w)` reports the latest search cost and
`part_peak_pairs(w)` the pair high water mark. Set the per-search budget
with `part_search_budget(w,n)`. The default is `64*cap + 16*pairs`.
Reserve enough pairs for the denser of the two searches. A regular liquid
lattice often needs around 16 pairs per particle. Allow headroom for
compression and changes of resolution.

`part_fault(w)` is sticky. Codes 1, 2, 3 and 4 indicate pair capacity,
candidate budget, hash probe exhaustion and numeric range respectively.
A fault can occur during a partially completed tick. Rebuild the world or
replay with corrected settings. A failed search never silently drops pairs.

## Render export

For an ordinary scene, [the simulation bridge](../render.flex) provides
`sim_spheres` with stable serial-based pick IDs and first-order velocity
guides. `sim_sphere_asset` produces tessellated meshes for interchange.
`sim_liquid_asset` reconstructs a liquid surface with interpolated density
gradient normals. `sim_fem_asset` extracts cold and hot material groups from
the continuum solver. The caller owns the returned meshes and can release
them with `asset_free` after upload or export.

See [Tidekeeper](../../../examples/tide/README.md) for a live solve, cached
shutter samples and a soundtrack driven by the contact impulses returned by
`part_reaction`. Sample that vector immediately after each `part_tick` to
retain individual impacts. It changes on the next step.

Import [render.flex](render.flex) for particles or [field.flex](field.flex)
for volumes and liquid meshes. Combine type bits in `mask`, such as 5 for
grains and rigid spheres. Output calls return record counts or −1 on error.
Use a separate destination. Capacities count records, not bytes.

| Call | Output |
| --- | --- |
| `part_point_count(w,mask)`, `part_points(w,dst,capacity,mask)` | 80-byte records. The first seven words are signed Q16 x, y, z, radius, vx, vy, vz. The final three words are integer kind, serial and material. |
| `part_splats(w,sim,mask,rgb,opacity,stretch,blend)` | Replaces the samples in an existing [FX simulator](../../fx/particles.md) with positions, diameters and velocities in mm and mm/s. Use RGB24, opacity 0–1000, stretch 0–1 and blend 0–3. |
| `part_triangles(w,dst,capacity,mask,detail)` | Outward spherical patches. Detail 0, 1 or 2 gives up to 8, 32 or 128 triangles per particle. |
| `part_field_new(nx,ny,nz,x,y,z,dx)` | Allocate an x-fastest binary64 scalar grid at the given origin and vertex spacing. Each dimension is 2–512 with at most 16,777,216 vertices. Release with `part_field_close(f)`. |
| `part_splat_field(w,f,mask)` | Replace the field with sampled volume fraction from compact kernels. Returns 1 on success. Pad the domain to avoid clipping. |
| `part_field_q12(f,dst,capacity)` | One 64-bit word per vertex, with unsigned Q12 occupancy in the low 16 bits. Use a cubic grid for scene volumes. |
| `part_field_triangles(f,dst,capacity,iso,id)` | Extract an outward isosurface with six tetrahedra per cube and a positive binary64 isovalue. Lower thresholds retain smaller droplets. |

Both triangle writers accept `dst=0, capacity=0` to count the exact output.
The [mesh builder](../../render/rdna_mesh/README.md) consumes 80-byte records
of nine signed Q16 coordinates and one material ID. Coordinates must lie
in [−4096,4096) metres. To reduce cracks at grid corners, field cuts stay
at least two Q16 ticks along a grid axis from either endpoint, capped at
one quarter of a cell. Keep the grid spacing well above that precision.
Quantized degenerate faces are dropped. Discard
any partial output on failure. A single renderer tree accepts at most
65,535 triangles. The renderer sets the upload and material policy.

```flex
import "libs/physics/particles/demo.flex";

fn main() {
    let w=part_demo_water();
    let f=part_demo_field();
    let ok=w && f && part_demo_step(w,400) && part_splat_field(w,f,2);
    if ok {
        let iso=part_ratio(35,100);
        let count=part_field_triangles(f,0,0,iso,1);
        ok=count>0 && count<=65535;
        if ok {
            let triangles=alloc(count*80);
            ok=triangles>0 && part_field_triangles(f,triangles,count,iso,1)==count;
            // Consume the mesh here while the buffer is alive.
            if triangles>0 { syscall(11,triangles,count*80,0,0,0,0); }
        }
    }
    part_field_close(f);
    part_close(w);
    return !ok;
}
```
