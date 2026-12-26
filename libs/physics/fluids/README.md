# Gas, fire and heat

Use [air.flex](air.flex) for deterministic gameplay, including headless
servers and WebAssembly. A renderer can add fine detail with
[plume.flex](plume.flex). The [film solver](#film-solver) runs a separate
high-resolution simulation on an RDNA GPU. Both use the packed lanes from
[fields.flex](fields.flex), with different velocity units.

## Room air

This example feeds a burner for 12 steps, then opens a hole and lets
smoke rise through the ceiling. Call `air_step` at a fixed cadence.

```flexscript
import "libs/physics/fluids/air.flex";
fn main() {
    let s=air_new(12,10,12,0);
    if !s {return 1;}
    let z=0;
    while z<12 {
        let x=0;
        while x<12 {air_open(air_at(s,x,4,z),0,0,0);x=x+1;}
        z=z+1;
    }
    let fire=air_at(s,6,1,6);
    let i=0;
    while i<24 {
        if i<12 {air_feed(s,fire,1050,2750,400);}
        if i==12 {air_breach(s,air_at(s,6,4,6),0,255,0);}
        air_step(s);
        i=i+1;
    }
    if gas_smoke(air_gas(air_at(s,6,5,6)))>0 {return 0;}
    return 1;
}
```

- `air_new(nx,ny,nz,vent)` creates a closed grid with +Y up. A nonzero
  `vent` opens the top. Each extent is 1–512 cells and the product is at
  most 4,194,304. Storage is 32 bytes per cell including a one-cell halo
  and 8 bytes per interior cell for the active list. Reuse the allocation
  across matches with `air_clear(s,vent)`. It also removes all obstacles.
- `air_at(s,x,y,z)` takes zero-based cell coordinates and returns zero
  outside the grid. Set the open fraction on each axis with
  `air_open(c,x,y,z)` (0 sealed, 255 open). Use `air_breach(s,c,x,y,z)`
  during destruction to give newly opened channels an initial impulse
  from the difference in heat across the wall.
- `air_feed(s,c,smoke,heat,fuel)` adds signed Q12 amounts (4096 = 1).
  Cooling can remove heat and fuel. `air_push` changes the three positive
  faces directly. `air_impulse` chooses the downstream face on each axis.
  Velocity uses Q12 cells per step, limited to 0.75 cells per step.
  `air_splat(s,x,y,z,r,smoke,heat,fuel,thrust)` applies a radial source
  through open faces. Coordinates and radius use thousandths of a cell
  relative to the centre of cell (0,0,0). The maximum radius is 32 cells.
  An impulse reserves a single step of outward expansion before pressure
  equalises. A sealed domain has zero net expansion.
- `air_step(s)` wakes neighbours, applies buoyancy, projects the staggered
  velocity field, exchanges gas across faces and burns and cools the gas.
  It returns the number of active cells. Enumerate these in order with
  `air_active(s,i)` for `0 <= i < air_count(s)`. Read the current gas,
  previous gas and velocity with `air_gas`, `air_history` and `air_flow`.
  For a replay hash use `air_index(s,c)` instead of a pointer and include
  `air_expansion(c)` for any pending blast. Keep source order and step count
  identical on all peers.

Run the portable tests from the repository root with
`PORTABLE_ONLY=1 tests/fluids/run.sh`. They cover pressure projection,
transport, vents, openings, cooling and atlas packing.

## GPU detail for room air

[atlas.flex](atlas.flex) supports grids up to 100 × 18 × 100. Allocate
`a=air_atlas()` once. Skip empty frames when `air_atlas_bounds(s,a)`
returns zero. Otherwise it picks 1–4 samples per axis per coarse cell.
Call `air_atlas_pack(s,a,t)` with `t` from 0 (previous gas) to 256
(current gas). The atlas uses one 1024 × 512 RGBA8 input texture.

Compile [plume-fragment.seta](plume-fragment.seta) for the renderer's
full-screen vertex stage with depth testing and writes disabled. Create
`p=plume_new(device,material)` once. `plume_solve(p,a,x,y,z,ms)` takes
the world position of the lower corner of the cropped grid in thousandths
of a cell and the match time in milliseconds. Use six full-screen passes
to predict motion, measure divergence, relax pressure twice, project and
advect. This reconstructs the fine flow on each call, independent of
frame rate and camera position. Bind the scene target again after solving.
Use `plume_grid(p)` and `plume_origin(p)` for the two vec4 uniforms
containing the coarse extents and refinement, and the world origin and
time. Release the targets with `plume_close(p)` before closing the device.

`plume_density(p)` and `plume_velocity(p)` return textures with six XZ
slices per row, advancing along Y. Density RGB stores smoke, heat and
fuel at 16, 32 and 6 Q12 units per byte respectively. Decode velocity
as `(rgb * 255 - 128) / 112` cells per step. Alpha stores openness.
Both textures use the same dimensions and refinement from
[atlas.flex](atlas.flex). The three 1024 × 1024 scratch targets and the
input texture use 14 MiB in total. Keep these details out of gameplay.

## Film solver

[gas.flex](gas.flex) runs an incompressible, variable-temperature gas in a
unit cube with **+Y up**. It uses Flexscript word kernels, the direct
`rdna-gfx1201` encoder and the [Linux HSA adapter](../../../lib/hsa.flex).
The simulation needs no HIP compiler, graphics context or C++ code. A caller
can render the GPU snapshot, download a volume or couple selected cells to
particles and rigid bodies.

### Build and run

From the repository root, with a working gfx1201 HSA device and access to
`/dev/kfd` and the Radeon render node, run

```sh
libs/physics/fluids/build.sh build/fluids-test
tests/fluids/run.sh
```

The test script rebuilds all 14 code objects and its native Flexscript host.
It accepts an optional output directory. Both scripts honor `FLEXSCRIPT`
and otherwise use `build/flexscript-rt`.

## Film bridge

[demo.flex](demo.flex) seeds a hot plume and feeds it from a pulsing burner
and three orbiting jets. It opens the top boundary. Give the constructor a
directory string ending in `/`. Each step takes an elapsed number of
milliseconds, including zero. For example, the following samples the plume
after 1.5 seconds.

```flexscript
import "libs/physics/fluids/demo.flex";
fn main() {
    if !hsa_open() {return 1;}
    let n=64;
    let s=gas_demo_new(n,"build/fluids-test/");
    if !s {hsa_close();return 2;}
    let bytes=n*n*n*8;
    let dst=alloc(bytes);
    let status=gas_demo_step(s,1500);
    if !status {status=gas_demo_download(s,dst);}
    // Consume the packed volume here.
    syscall(11,dst,bytes,0,0,0,0);
    gas_demo_close(s);
    hsa_close();
    return status;
}
```

The host buffer holds exactly `n³` little-endian 64-bit words. Its index is
`x + n*(y + n*z)`. Bits 0–15 are smoke density in Q12, bits 16–31 are
temperature clamped to 0–4096 and the upper 32 bits are zero. Density can
exceed 4096. Solids are transparent in this snapshot. The raw cell download
retains heat inside solids. The plume is designed for 0–3 seconds at 32³ or
higher, with more visible curls at 64³.

For a GPU renderer, `gas_snapshot_gpu(s)` returns a borrowed GPU pointer in
the same unpadded layout, or zero on failure. Finish reading it before
another solver operation reuses the transfer scratch. The simulation owns
all device allocations and modules. `gas_demo_close` and `gas_close` leave
the caller's HSA session open. Serialize calls using the shared HSA queue.

## Simulation API

Import [gas.flex](gas.flex) for a blank domain. `gas_new(n,dir)` returns
an opaque state or zero on failure. Supply `4 <= n <= 256` after opening
HSA. The domain initially contains cold gas and has six closed, insulating
sides. Mutating commands and downloads return zero on success and a nonzero
error otherwise. Times in milliseconds must be in 0–60000.

| Call | Effect |
| --- | --- |
| `gas_step(s,ms)` | Advances velocity, pressure, advection, heat and combustion. |
| `gas_tick(s,remainingUs)` | Runs one adaptive substep and returns consumed microseconds, or −1 on failure. Useful to exchange impulses after each projection. |
| `gas_time_us(s)`, `gas_substeps(s)` | Read the coupled simulation clock and substep count. |
| `gas_vent(s,open)` | With 1, opens the +Y boundary to zero pressure and cold ambient inflow. With 0, seals it. |
| `gas_box(s,x0,y0,z0,x1,y1,z1,cell,velocity)` | Replaces a half-open box of integer voxels. Solids reject smoke, fuel and velocity. |
| `gas_splat(s,x,y,z,r,smoke,heat,fuel,vx,vy,vz)` | Adds a spherical impulse. Position and radius are Q12 fractions of the domain. Signed scalar and velocity increments are peak values, weighted by `max(0,1-distance²/r²)²`. A solid accepts only heat. |
| `gas_download(s,dst)` | Writes the unpadded film snapshot. |
| `gas_upload_cells(s,src)`, `gas_download_cells(s,dst)` | Transfer all raw cells. Interior material tags 0–2 are supported. Solids must carry zero smoke and fuel. |
| `gas_upload_velocity(s,src)`, `gas_download_velocity(s,dst)` | Transfer staggered face velocities. |
| `gas_download_pressure(s,dst)` | Transfers the signed pressure correction from the last projection. |
| `gas_peak_velocity(s)` | Reduces the maximum absolute face speed on the GPU and returns Q16, or −1 on error. |
| `gas_close(s)` | Releases the state. |

Full-field transfers use the same X-fastest word ordering as the snapshot.
`gas_cell(smoke,heat,fuel,material)` packs four successive 16-bit lanes.
The first three are unsigned Q12 and saturate at 65535. Read them with
`gas_smoke`, `gas_energy` and `gas_fuel`. Read the last lane with
`gas_material`. The [field helpers](fields.flex) also work in GPU kernels.

| Material | Meaning |
| --- | --- |
| 0 | Fluid, with temperature equal to stored heat. |
| 1 | Conducting, impermeable wall. |
| 2 | Fusible wall, with phase determined by enthalpy. |

`gas_velocity(u,v,w)` packs three signed 21-bit Q16 values in domain widths
per second. The three components at a cell represent its **positive** X, Y
and Z faces. Use `gas_u`, `gas_v` and `gas_w` to unpack. After importing
an arbitrary velocity, call `gas_project(s)` to enforce impermeability and
reduce divergence before a separate transport pass.

`gas_advect_velocity(s,ms)`, `gas_project(s)`, `gas_transport(s,ms)` and
`gas_thermal(s,ms)` can also run independently. These split operations
leave the coupled clock unchanged. Thermal-only steps include combustion,
cooling and phase changes according to the current settings.

## Settings

Each setter validates the complete group before writing it. A Q12 value
of 4096 represents one. For a passive tracer, set lift, weight, confinement,
drag, thermal diffusivities and all reaction and loss rates to zero.

| Setter | Units and defaults |
| --- | --- |
| `gas_solver(s,maxStepUs,sweeps,omegaQ12,sparse)` | Maximum 1–100000 µs, 1–256 red/black pairs, relaxation 2048–8064 and sparse flag 0 or 1. Defaults are 20000, 12, 6758 and 1. |
| `gas_diffusion(s,air,solid)` | Q12 grid cells²/s. Defaults are 4096 and 16384. Multiply a diffusivity in domain widths²/s by `n²` when changing resolution. |
| `gas_forces(s,lift,weight,drag,confinement)` | Lift and weight are signed Q12 domain widths/s² per unit heat and density. Drag and confinement are Q12/s. Defaults are 6144, 384, 512 and 24576. |
| `gas_combustion(s,ignition,burn,heatYield,smokeYield,cooling,decay)` | Q12 ignition temperature, burn rate/s, heat and smoke per fuel, heat loss/s and smoke loss/s. Defaults are 1024, 12288, 6144, 3072, 4096 and 512. |

## Coupling

`gas_probe_many(s,points,count,dst)` gathers up to `n³` samples in batches
without a full download. Each host point is one `gas_xyz(ix,iy,iz)` word of
integer voxel indices. Allocate a separate 48-byte output record per point.

| Byte offset | Word |
| --- | --- |
| 0 | Raw cell, including the obstacle tag. |
| 8 | Packed velocity reconstructed at the cell centre. |
| 16 | Last pressure correction. |
| 24, 32, 40 | Signed pressure reactions on the solid along X, Y and Z. These are zero in gas. |

The pressure variable is the time-integrated pressure divided by reference
density and cell width, in the same Q16 units as velocity. Each reaction
is negative-side pressure minus positive-side pressure. For a domain width
`L` metres, cell width `dx=L/n` and reference density `rho`, multiply a
reaction by `rho * dx³ * L / 65536` for impulse in kg m/s. Sum over the
body's voxels after **each** `gas_tick` to feed momentum into a body solver.
Use a torque arm from each sample to the centre of mass if needed.
Rasterize changed geometry with boxes or a cell upload. The caller owns
body motion, displaced gas handling and the reaction integration.

For GPU coupling, `gas_cells_gpu`, `gas_velocity_gpu` and `gas_pressure_gpu`
return borrowed padded buffers. Reacquire them after stepping because
fields swap. `gas_offset(n,x,y,z)` gives the byte offset of an interior
cell. Leave both ghost layers untouched. Finish external writes before the
next solver call and use `gas_velocity_changed(s)` after velocity writes
to invalidate the cached speed bound.

## Numerical model and limits

1. A wave reduction measures peak face speed. The solver bounds trilinear
   MAC backtraces to 0.86 cell and the thermal diffusion number to 0.15.
   Velocity advection reconstructs the transverse components from four
   straddling faces. Drag, thermal buoyancy, smoke weight and vorticity
   confinement follow.
2. A finite-volume divergence and matching pressure gradient share the
   open-face mask. Red–black SOR solves a seven-point pressure system with
   a reduced degree at solid walls. Each colour runs in its own ordered HSA
   dispatch. A fixed sweep budget leaves a residual, especially for large,
   low-frequency flow. Raise the sweep count when needed.
3. A second peak reduction protects transport after forces. Conservative
   MUSCL sweeps with a monotonized central slope alternate XYZ and ZYX.
   They subcycle at a maximum of 0.48 cell per axis. The two owners of a face
   use the same rounded flux. A rotating threshold moves single-count
   tracers and complementary rounding prevents a double withdrawal from
   a donor with two outgoing faces. A closed domain preserves each scalar
   up to saturation, reactions and deliberate sources.
4. Conductive exchanges use equal heat capacities and harmonic mean
   conductance across a gas/solid face. A shared rotating rounding threshold
   allows weak heat flow. A per-face bound prevents quantization overdraft.
   Temperature differences below six Q12 counts can stall. Above ignition,
   fuel converts to heat and smoke at a first-order rate. Burn and loss
   rates use a separate rotating threshold so traces can burn and decay.
5. For material 2, `gas_temperature(cell)` accounts for a fusion plateau
   at Q12 temperature 3072 over enthalpy 3072–4096. Use
   `gas_melt_fraction(cell)` for the liquid fraction in Q12. A second plateau
   at 5120 covers enthalpy 6144–8192. At 8192 the wall releases gas with
   2048 smoke, 1024 fuel and the remaining sensible heat. The melt stays in
   place until boil-off. These are normalized effects parameters.

Sparse mode marks occupied 8×4×4 bricks in both scalar buffers and adds a
one-brick halo. Transport and thermal kernels skip dormant bricks.
`gas_active_tiles(s)` reports the last marked count, including the halo.
`gas_tile_count(s)` gives the full count. Velocity and pressure stay global.
Storage is dense, about `56*(n+4)³` bytes plus tile masks and modules.
Spatial resolution stays uniform.

This is a low-Mach visual effects model. It has no free liquid surface,
compressible shock wave, oxygen kinetics, moving-wall velocity condition
or calibrated material database. The source preset compensates for coarse
grid diffusion. Changing the timestep sequence or resolution can change
the exact plume.

The [hardware checks](../../../tests/fluids/check.flex) cover odd grids,
snapshot bounds, probe batching, divergence and energy, an analytical
advected shear, scalar conservation and centroids, leakage, vent flux,
combustion, low-energy conduction, phase transitions, buoyancy, adaptive
steps, sparse/dense equality and the three-second demo.
