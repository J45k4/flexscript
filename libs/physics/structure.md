# Breakable lattice solver

[structure.flex](structure.flex) implements a CPU solver for equal-mass nodes.
A node carries position, linear velocity, angular velocity and a spherical
contact proxy. A link transmits axial forces. A pair of separated layers
with diagonal links resists bending through tension and compression.

```flex
let w=st_world(2,1);
let a=st_init(w,0,0,0,0,100);
let b=st_init(w,1,10000,0,0,100);
let link=st_link(w,0,1,50,180,100,20);
store64(b+24,500);
let failures=st_step(w);
```

Initialize each node once with a positive radius before adding links.
The link arguments after the indices are yield strain, failure strain,
stiffness and damping. Strains are in parts per thousand. For stiffness
use 1000 k dt² / mass and for damping use 1000 c dt / mass. Velocities
are displacements per tick. Spin uses microradians per tick. Use sufficient
integer precision for the smallest impulse. Keep squared distances, cross
products and intermediate force products within signed 64-bit range.

Each tick applies spring impulses, advances positions, then resolves
overlap with earlier nodes in the 27 adjacent spatial hash cells including
the current cell. Springs lose stiffness and accumulate permanent set above
yield. Total damage of 1000 or a single overload breaks a link permanently.
The return value counts new breaks. Each pair receives opposite impulses.
The contact model uses restitution 0.3, friction 0.4 and solid-sphere
inertia. The solver uses one ordered pass, so results depend on node order.
Reduce the timestep for stiff structures and fast collisions. Contact is
discrete and objects can tunnel. There is no continuum stress tensor,
material calibration, fluid solver or exact mesh contact.

The [film test](../../examples/droplet/native/structure-test.flex) exercises
the material law, momentum, contact, rest equilibrium and deterministic
replay. Run it through [test.sh](../../examples/droplet/native/test.sh)
after building the film.
