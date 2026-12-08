# Flexible ribbons

Import `libs/physics/ribbon.flex` for a host-side overlay on rigid-body contact.
It models a strip as oriented bodies joined by four axial fibers, shear and
torsion. This extends the point-chain model with finite width and a cross
section. The caller creates the contact shapes and chooses the material inputs.

- `rc_chain(world, ids, count, stretch, bend, damping, half_width, half_thickness)`
  creates a ribbon from 3 to 128 distinct bodies in their rest poses. Numeric
  material inputs are binary32 words in SI units. Local X runs along the strip,
  local Y across it and local Z through its thickness.
- `rc_step(chain)` advances one ribbon. `rc_step_group(chains, count)` sums the
  forces from up to 128 disjoint ribbons and advances their common world once.
  Both preserve caller-supplied body forces and torques.
- `rc_folded_shear(chain, 1)` selects the experimental shear law for links
  whose directions are nearly opposed. The standard law is the default.
  Torsion can still reject exactly opposed segments. Integration is explicit
  and construction checks the timestep, inertias and stiffness bounds.
- `rc_close(chain)` releases the ribbon. Close ribbons before their world.

The host-native force kernel is optional. Build `native/ribbon.c` as a C11
shared library with `-fno-fast-math -ffp-contract=off`. Define
`PHYSICS_FOLDED_RIBBON_SHEAR` for the alternate material law. Import
`libs/physics/native/ribbon.flex`, call `rc_native_open(path)`, use
`rc_native_step_group(backend, chains, count)`, and close it with
`rc_native_close(backend)`. Every ribbon in a group must use the backend's
shear mode. The same rigid-body solver advances both paths.

Run the standalone parity test with
`python scripts/test-physics-ribbon.py --compiler build/flex`. It compares
portable and native trajectories for standard and folded material and checks
preservation of external forces and torques.
