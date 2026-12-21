# Continuum destruction and heat

This CPU library advances deformable solids and sheets, transfers failed
elements into spinning fragments, and exchanges heat across faces and
contacts. All implementation and tests use existing Flexscript operations.
The solver uses the binary64 arithmetic shared with the CAD library. The
import of `lib/gpu.flex` registers the existing native arithmetic lowerings.
No device, graphics context, native extension or foreign library is needed.

## Impact shot

Import [demo.flex](demo.flex). The bridge accepts integer **delta milliseconds**.
The state owns the panel, projectile and all simulation storage. Allocate
the output once and reuse it.

```flex
import "libs/physics/continuum/demo.flex";

fn main() {
    let state=fem_demo_new();
    if !state { return 1; }
    let capacity=fem_demo_capacity();
    let dst=alloc(capacity*80);
    if !fem_demo_step(state,960) { return 2; }
    let count=fem_demo_triangles(state,dst,capacity,1,2);
    fem_demo_close(state);
    if count<2000 || count>capacity { return 3; }
    return 0;
}
```

- `fem_demo_new()` returns a persistent handle or zero. `fem_demo_close(state)`
  releases the complete native Linux arena. The caller owns `dst`.
- `fem_demo_step(state,ms)` returns one on success. Zero elapsed time is
  valid. Negative deltas return zero. Every millisecond runs one fixed tick,
  so frame partitioning and extra geometry reads leave replay unchanged.
- `fem_demo_triangles(state,dst,capacity,material,hotMaterial)` returns the
  number of complete triangles written. Capacity is measured in triangles.
  Each record has **ten signed 64-bit words** in the order
  `ax ay az bx by bz cx cy cz materialID`. Coordinates are local-space
  metres scaled by 65536 and rounded to nearest. The final word is a positive
  one-based ID. An invalid cold ID becomes 1 and an invalid hot ID uses
  the cold ID. Short buffers receive a deterministic prefix.
- `fem_demo_capacity()` gives a worst-case bound of 5,728 triangles including
  the clamp, 24 fasteners, projectile, newly exposed walls and fragments.
  The initial frame emits 2,268. Supply the bound for a complete surface.
- `fem_demo_world(state)` and `fem_demo_projectile(state)` borrow live
  handles. `fem_demo_show_projectile(state,0)` hides its 128 triangles
  when another layer supplies the visible striker. It still collides.

The 4 × 3 m sheet spans XY, with +Y up, the front toward +Z and a support
plane at Y = −1.5 m. The rim extends to about ±2.045 m by ±1.535 m. Three
formed ribs and two transverse swages follow the deformable mesh. The
beveled clamp and bolts cover the pinned rim and have no collision shapes.
A 90 kg, 0.44 m radius heated sphere approaches obliquely from +Z. It
reaches the sheet around 0.75 s, opens the center by 0.9 s and ejects
chips and melt toward −Z. A three-quarter view around 0.9–1.2 s shows
the sheet and outgoing fragments. The hot material applies above 650 K,
including the incoming sphere.

The demonstration uses effective stiffness, density, heat transfer and
gravity chosen for a film-scale shot. Its failure pattern emerges from the
contact and constitutive models. The settings do not describe a measured
alloy or predict the resistance of a real panel.

## Building another world

Import [solver.flex](solver.flex) for dynamics or [surface.flex](surface.flex)
for dynamics and extraction. Physical arguments and results are **IEEE
binary64 bit patterns**. Use `fem_i(integer)` and `fem_ratio(numerator,denominator)`.
Counts, indexes, flags, event kinds, material IDs, addresses and demo
milliseconds are ordinary integers. Units are metres, kilograms, seconds,
kelvin, joules and pascals. Gravity is a vector, with no privileged solver
axis.

```flex
import "libs/physics/continuum/solver.flex";

fn main() {
    let w=fem_world(3,1,1);
    if !w { return 1; }
    let m=fem_material(w,fem_i(1400),fem_i(540000),fem_ratio(29,100));
    fem_plasticity(m,fem_i(14500),fem_i(26000),fem_ratio(4,100),fem_ratio(17,100),fem_ratio(22,100));
    fem_response(m,fem_ratio(3,10000),0,fem_ratio(9,10),fem_ratio(7,10));
    let a=fem_add_node(w,0,0,0);
    let b=fem_add_node(w,fem_one(),0,0);
    let c=fem_add_node(w,0,fem_one(),0);
    fem_pin(a,1);
    fem_pin(b,1);
    let sheet=fem_add_shell(w,a,b,c,fem_ratio(24,1000),m);
    let ball=fem_sphere(w,fem_ratio(1,4),fem_ratio(1,4),fem_one(),fem_ratio(1,5),fem_i(5));
    fem_velocity(ball,0,0,fem_i(-6));
    if !sheet || !ball || !fem_prepare(w) { return 2; }
    let ticks=fem_advance(w,fem_ratio(1,4));
    let ok=ticks>0 && fem_check(w) && fem_contacts(w)>0;
    fem_close(w);
    return !ok;
}
```

### Ownership and setup

`fem_world(nodeCapacity,elementCapacity,sphereCapacity)` allocates one
arena. Pass capacities from 0 to 1,000,000 with a nonzero sum. An extra
rigid slot per element is reserved for debris. `fem_close(w)` releases a
native Linux allocation. For caller storage, use `fem_world_bytes(n,e,b)`
and `fem_world_init(buffer,bytes,n,e,b)`. Release that storage through its
original owner. All handles are pointers into the arena and remain valid
until it is reset or released. A world uses its own scratch space. Access
one world serially. Stepping and extraction allocate no memory.

Configure each material **before** its first element. A world stores up
to 32 materials. Constructors return a handle or zero. Configuration
functions return a nonzero value on success.

| Function | Parameters and behavior |
| --- | --- |
| `fem_material(w,rho,E,nu)` | Positive density and Young's modulus, −1 < Poisson ratio < 0.5. Defaults to elastic response. |
| `fem_plasticity(m,sy,H,onset,failure,edgeLimit)` | Initial yield and linear hardening in Pa. Zero yield disables plasticity. Damage grows from onset to failure in equivalent plastic strain. Zero failure disables this criterion. A positive edge limit also breaks on mechanical tensile strain. |
| `fem_thermal(m,k,cp,Tref,Tm,Tb,Lm,Lv,alpha)` | Conductivity in W/(m K), specific heat in J/(kg K), initial stress-free temperature, melting and boiling points, latent heats in J/kg and expansion per K. Defaults are 0, 500, 293, 1800, 3100, 270000, 6000000 and 0. |
| `fem_response(m,tau,bend,beta,softening)` | Kelvin damping time in seconds, plate rigidity multiplier, plastic work fraction converted to heat, fractional thermal stiffness loss at melt onset. The last two range from 0 to 1. Defaults are 0, 1, 0.9 and 0. |
| `fem_add_node(w,x,y,z)` | Creates a node at rest. `fem_velocity(p,vx,vy,vz)` sets node or body velocity. `fem_pin(p,on)` fixes or releases a node. `fem_load(p,fx,fy,fz)` sets a persistent external nodal force in N. |
| `fem_add_shell(w,a,b,c,t,m)` | Three node handles, positive thickness, material. Consistently wound triangles give shared front and back surfaces. A zero bend multiplier gives a membrane for cloth. |
| `fem_add_tet(w,a,b,c,d,m)` | Four noncoplanar node handles, either reference orientation. |
| `fem_strength(e,factor)` | Positive multiplier on damage and edge strain thresholds for local flaws. |
| `fem_prepare(w)` | Freezes topology, finds matching edges or faces and constructs bend and conductance terms. Rejects duplicates and nonmanifold interfaces. Heat, break, step and extraction also prepare lazily. |
| `fem_sphere(w,x,y,z,r,mass)` | Positive radius, nonnegative mass. Zero mass gives a prescribed body that moves at its set velocity. Spheres may be added after preparation. |
| `fem_sphere_heat(b,C,T,G)` | Positive total heat capacity in J/K, temperature in K and contact conductance in W/K. Without this setting an external sphere has no thermal reservoir. |
| `fem_plane(w,nx,ny,nz,h)` | Normalize n and keep points in n·x ≥ h. `fem_plane_off(w)` removes the plane. |
| `fem_gravity(w,x,y,z)`, `fem_contact_settings(w,e,mu,drag)` | Acceleration, restitution from 0 to 1, nonnegative friction and linear drag per second. Defaults are zero gravity, 0.2, 0.4 and 0. |
| `fem_ambient(w,h,T)` | Convective exchange in W/(m² K) on exposed areas. Disabled by default. |

### Advancing and inspecting

`fem_step(w,dt)` takes one positive fixed step and returns one on success.
It assembles forces, commits plastic state, kicks velocities, drifts
positions, resolves contacts and deposits heat. `fem_advance(w,duration)`
chooses substeps and returns their count or −1 on failure. After preparation
`fem_step_limit(w)` estimates a conservative elastic timestep from minimum
altitude, longitudinal wave speed and viscosity. A zero value means there
are no elements. `fem_advance` also limits a sphere's free flight under
gravity to a quarter radius per tick. The fixed demo uses an independently
tested 1 ms tick. Recheck stability and refinement when changing mesh,
loads, bend stiffness or material.

`fem_heat(w,e,joules)` immediately adds or removes heat, rejecting cooling
below absolute zero. `fem_thermal_step(w,dt)` advances heat alone and
subcycles diffusion using at most half the explicit bound
`fem_heat_limit(w)`. It advances no mechanical clock. `fem_break(w,e)`
releases a live element immediately and returns its fragment handle.
`fem_assemble(w,0)` evaluates stress and nodal internal force without
committing plastic flow. Positive dt commits flow and queues heat, so
avoid calling it a second time before `fem_step`.

- Query `fem_node_count`, `fem_element_count`, `fem_body_count` and
  `fem_node(w,i)`, `fem_element(w,i)`, `fem_body(w,i)` using zero-based
  indexes. The body table retains inactive slots after vaporization.
  Node and body positions begin at their handle and velocities at +24.
  Each vector uses three adjacent 8-byte words. Node internal force is
  at +48. Body spin is at +48, quaternion xyzw at +72, radius at +120
  and live flag at +144.
- `fem_state(e)` returns 0 for attached material, 1 for a rigid shard,
  2 for a detached bead and 3 for fully ablated material. A bead can
  freeze and retains its detached topology. Use `fem_liquid(e)` for the
  current liquid fraction of surviving material.
- `fem_corner(e,i)` and `fem_neighbor(e,i)` access the original simplex and
  the neighbor opposite corner i. `fem_vertex(w,e,i,out)` writes a current
  attached or rotating shard corner. `fem_fragment(e)` returns the rigid
  slot if released.
- `fem_stress(e)` points to six second Piola components in order
  xx, yy, zz, xy, yz, zx. Shears are tensor components.
  `fem_mises(e)`, `fem_plastic_strain(e)`, `fem_damage(e)`,
  `fem_temperature(e)`, `fem_energy(e)`, `fem_volume(e)` and
  `fem_remaining(e)` report material state. Stress reflects the most
  recent force evaluation.
- `fem_total_mass(w)`, `fem_momentum(w,out)`, `fem_kinetic(w)` and
  `fem_total_heat(w)` cover retained material and configured external
  bodies. Add `fem_vapor_mass(w)`, `fem_vapor_energy(w)` or the three
  momentum words at w+272 for the ejected contribution.
  `fem_breaks(w)`, `fem_melts(w)` and `fem_contacts(w)` are cumulative
  counters. One cell may break first and melt later.
- `fem_check(w)` checks finite state. `fem_fault(w)` is sticky, with 1
  for unavailable fragment storage, 2 for invalid numerical state,
  3 for inversion or collapse with fracture disabled, 4 for a failed
  plane-stress solve and 5 for excessive thermal subcycling. Stop using
  a faulted trajectory. A failed step may have partially advanced it.

### Geometry and events

`fem_surface_triangles(w,dst,capacity,cold,hot,thresholdK,includeBodies)`
uses the demo triangle layout for arbitrary worlds. Use the same
`includeBodies` flag in `fem_surface_capacity(w,includeBodies)` to size the
output. Attached triangles use area-weighted normals to extrude the sheet.
Only exterior solid faces and exposed sheet edges are emitted. Surface
reads consume no simulation time.

An optional transition stream supports secondary effects without a
dependency on a renderer or fluid simulation. Bind caller storage with
`fem_events_bind(w,buffer,slots)` and `fem_event_bytes(slots)`. Inspect
`fem_event_count(w)` and `fem_event(w,i)` after a frame, then call
`fem_events_clear(w)`. The buffer must remain valid until unbound with
`fem_events_bind(w,0,0)`. Overflow increments `fem_events_dropped(w)`
and leaves simulation unchanged. Each 104-byte event snapshots these fields.

| Byte offset | Meaning |
| --- | --- |
| 0, 8 | Kind (1 fracture, 2 melt release, 3 vapor packet) and zero-based tick, both integers |
| 16, 24 | Time in seconds and integer element index |
| 32, 56 | Position and velocity, three binary64 words each |
| 80, 88, 96 | Affected mass, temperature, thermal energy. For kind 3 the mass and energy belong to the ejected packet. |

Fracture is sampled during force assembly and thermal transitions at the
end of the mechanical tick. Direct heat calls use the current world time.

## Numerical model and limits

The formulation uses first-order tetrahedra and constant-strain triangles
with lumped mass. In material coordinates the Green strain is
`(FᵀF − (1 + α ΔT)² I)/2`. Subtracting plastic strain gives the elastic
trial strain. The stress law uses isotropic St Venant–Kirchhoff elasticity,
a J2 radial return with linear hardening and a local Newton solve for
zero returned through-thickness stress in shells. Internal forces are
`−V F S ∇N`. Shared-edge bending uses the signed dihedral gradient and
plate rigidity `E t³ / (12 (1 − ν²))`. The plastic moment cap updates the
stress-free angle. Kelvin damping uses the symmetric rate of Green strain.

Each cell has one thermal reservoir. Adjacent cells exchange equal and
opposite joules through series resistances from centroids to a shared face.
This finite-volume approximation is most accurate on orthogonal dual
grids. Plastic and viscous work, friction, inelastic impact, ambient
exchange and body contact feed enthalpy. Specific heat is constant.
Fusion stores latent heat at Tm. At Tb, excess enthalpy expels mass at
the vaporization cost and carries away its linear momentum. The last
packet receives any excess superheat.

Failed cells leave the force assembly. Their lumped masses become a
rigid shard at the centroid with matching linear and angular momentum.
A scalar inertia upper bound avoids adding kinetic energy in the projection.
The local corner geometry follows a normalized quaternion. Fracture removes
whole cells and is mesh dependent. It can leave surviving cells connected
at a single node. Melt becomes a volume-equivalent collision bead. The
model has no liquid pressure solve, flow field, vapor transport or
re-welding. Quasistatic damage, drag, constraints and fragment projection
can remove energy. The heat ledger is not a complete mechanical energy law.

Contacts use a refitted mesh AABB tree, a stable sphere sweep, closest
points on exposed triangles, barycentric impulse weights, Coulomb friction
and separate penetration correction. Shards use inradius sphere proxies.
The plane sees mesh nodes and spheres. Contacts are discrete and ordered.
There is no general deformable self-contact, continuous collision
detection or exact rigid polyhedron contact. Fast motion, strong compression,
large plastic strains and stiff thin elements need independent timestep
and mesh studies. Fixed-clock replay makes a chosen shot reproducible.
The exact set of failed elements can change under timestep refinement.

## Tests

Run from the repository root with the prebuilt native compiler.

```sh
tests/continuum/run.sh -v
FEM_LOWERING_MODE=reference tests/continuum/run.sh -v
```

All generated executables go in `build/continuum-test`. The
[mechanics tests](../../../tests/continuum/mechanics.flex) check patch
stresses, all 12 tetrahedral force components against independent energy
differences, rigid motion, plastic consistency, hinge bending and an
oscillator with analytical frequency `sqrt(3 E / rho)`. The
[thermal tests](../../../tests/continuum/thermal.flex) include a two-cell
relaxation with `ΔT = 100 exp(−6 t)`, phase changes, energy and mass
ledgers, and contact-driven ablation. Both time refinements check the
expected first-order error reduction. The
[contact tests](../../../tests/continuum/contact.flex) exercise momentum,
friction, spin, rotating debris and a fast projectile. The
[demo tests](../../../tests/continuum/demo.flex) verify guard words, material
IDs, dimensions, matching oriented edges on the physics surface before and
after impact, settling and byte-identical replay across different frame
partitions.

The oscillator starts one micrometre above equilibrium. Its displacement
error after a quarter period, divided by that amplitude, measured 0.03971,
0.01974 and 0.00984 at 20, 40 and 80 steps. The temperature-difference
error at 0.25 s measured 1.283 K, 0.635 K and 0.316 K at those resolutions.
