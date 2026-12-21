# Still Water — native RDNA4 edition

An original interpretation of the fleet attack in Liu Cixin's *The Dark Forest*.
The spherical hulls, gas giant, lighting, camera and compressed timeline are
artistic choices. All cuts contain bright flashes.

## Build and preview

From the repository root on Linux x86-64 with a gfx1201 GPU, access to
`/dev/kfd` and the ROCm HSA runtime installed under `/opt/rocm`, run

```sh
examples/droplet/native/build.sh
build/native-film/film --time 24000
```

The script uses `build/flexscript-head` to build the current compiler.
Set `FLEXSCRIPT` to a compiler that already supports `gpu_rdna_triangle_t`
to skip that step. The script compiles all ten image kernels and four
lighting kernels directly to AMDHSA code objects and runs the lighting bake.
The film uses no OpenGL, Vulkan, HIP compiler or display server for offline
rendering. The optional silent preview presents finished pixels with an SDL3
software surface. Escape exits. Use `build/native-film/short` for the
24-second edit.

## Ignition cut

Run `examples/droplet/encode_ignition.sh` to create
`build/droplet/ignition/ignition.mp4` (75 seconds, 1920 × 804, 24 fps).
This leaves the other exports intact. After building, preview the launch
and the passage through the ship with

```sh
build/native-film/ignition --time 7000
build/native-film/ignition --time 10800
```

[Ignition](ignition.flex) uses its own [timeline](native/output.flex).
The ring forms at 7.56 seconds, acceleration starts at 7.82 seconds and
the exterior approach begins at 8 seconds. From 11 to 14 seconds the
[interior camera](native/passage.flex) trails the probe down the reactor
shaft. It projects the probe and bulkhead layers in perspective. The
right-angle turn lasts one second starting at 46 seconds. The score
crossfades around the approach and turn to keep the impact synchronized.
The original two-minute and 24-second timelines retain the side view.

## Offline rendering

```sh
build/native-film/film --width 3840 --height 1608 --time 24000 \
    --samples 2 --capture build/native-film/activation.png
build/native-film/film --time 48000 --frames 12 --sequence build/native-film/impact-
examples/droplet/encode_structure.sh
examples/droplet/encode_long.sh
examples/droplet/encode.sh
```

The structural export writes `build/droplet/structure/structure.mp4` using libx264
at 1920 × 804. It uses two shutter samples by default and eight during
the last five seconds (`FINAL_SAMPLES`). The camera enters the formation
at 115 seconds, just before the last impact. All exports use the updated
scene. The structural export preserves the original masters and Rupture cut.
Running `encode_rupture.sh` again overwrites the Rupture cut with the current
scene.

The long export creates `build/droplet/native/still-water-4k.mp4`
(3840 × 1608 HEVC) and `still-water.mp4` (1920 × 804 H.264). Both have
2,880 frames at 24 fps and 48 kHz stereo. The short export creates
`build/droplet/native/droplet.mp4`. Existing earlier films are left intact.
The native editions use the spherical fleet and the Eclipse lighting.
The old `--spheres` and `--eclipse` encoder arguments both select this edition.

The encoder scripts rebuild automatically and stream the raw frames to FFmpeg.
Install Python with NumPy for the score, FFmpeg and ffprobe. The long export
requires HEVC and H.264 VAAPI encoding on `/dev/dri/renderD128` or the device
named by `VAAPI_DEVICE`. The short export uses libx264. Set `SAMPLES` for
a different number of shutter samples (default 2).

| Option | Meaning |
| --- | --- |
| `--time` | Start in milliseconds |
| `--width`, `--height` | 64–4096 by 64–2160, total pixel count divisible by 64 |
| `--samples` | 1–16 temporal samples per output frame over a 1/48-second exposure |
| `--capture` | Write one PNG using libpng, or the last frame if a count is supplied |
| `--sequence` | Prefix for numbered PPM frames |
| `--frames` | Output 1–2880 frames at 24 fps. Without a file option, pipe top-down RGBA8 from stdout |
| `--preview 1` | Force a live SDL software preview even with a frame limit |
| `--kernels` | Code-object directory with a trailing slash |
| `--lightmap` | Override the validated 4096 × 2048 RGBA8 lighting atlas |

## What runs on the GPU

The [Flexscript host](native/main.flex) uses HSA for all dispatches. Camera
matrices, mesh construction and screen-space tile lists are prepared on the CPU.

- [Probe](native/probe.flex) traces an orthographic ray through the BVH of a
  12,096-triangle lathed mesh. [Hardware queries](../../libs/render/rdna_mesh/hardware.flex)
  traverse boxes in compute code and execute `image_bvh64_intersect_ray` on
  triangle leaves. [Chrome](native/chrome.flex) derives a smooth normal at
  the hit and samples a second fleet view for the reflection.
- [Fleet](native/fleet.flex) shades projected spheres using the [static light
  bake](../../libs/render/rdna_bake/README.md). The formation has 2,000 ships.
  The fleet and explosion passes each process up to 64 candidates in a 32 × 32
  pixel tile. Very dense projections can omit distant or overlapping details.
- [Breach](native/breach.flex) stages a separate interior view at 34–48 s.
  [Blast](native/blast.flex) draws the moving probe, plasma and ejecta. The
  static atlas is supplemented by a directional flash from the preceding
  impact. Hull depth masks background plasma.
- [Fragment projection](native/fracture.flex) interpolates the structural
  cache, capped at 16,384 projected pieces per sample. [Shards](native/shards.flex)
  draws depth-tested spinning plates with cooling edges. Only the outer
  layer is drawn beyond 26 units. Both layers are culled beyond 62 units.
- [Image passes](../../libs/render/rdna_film) average HDR samples, extract
  highlights, apply bloom, tone mapping, vignette and grain and write the
  finished pixels directly to HSA host-visible memory.

## Structural simulation

The build runs [bake-hull.flex](native/bake-hull.flex) on the CPU and
stores `hull.bin` alongside the GPU kernels. [The hull](native/hull.flex)
has two layers of 864 nodes joined by 14,640 breakable links across the
cube-sphere faces. The [lattice solver](../../libs/physics/structure.md)
advances 780 ticks of 5 ms each. The shot applies a swept axial impulse
and a traveling pressure load to the inner shell. Local expansion reduces
pressure with an adiabatic exponent of 4/3. Failed links reduce the load
in proportion to the surviving connections. These are artistic load
parameters in scene units.

The cache contains 1,728 panel transition times followed by 391 snapshots
of position and two rotation channels. Values are signed 64-bit words.
At one third failed connections or 60 host units of radial displacement,
the renderer switches a panel from the intact sphere to a moving plate.
Surviving springs continue acting on it. The fleet reuses this response
with orientation and time remapped per hit. Contacts are local to one ship.
The plasma, sparks, illumination, interior shot and plate silhouettes are
still procedural.

The bake also records the endpoints and failure time of each link in
`build/native-film/edges.bin`. After building, run
`python3 examples/droplet/native/inspect-hull.py` with NumPy to generate
`build/droplet/structure/section.html`. The viewer tracks an equatorial
slice of the original hull in projection. The counter covers all links
in the entire ship. The faint reference circle shows the initial radius
as the camera zooms out.

Run `examples/droplet/native/test.sh` after the build for structural, hardware instruction,
mesh, headless frame and software presentation checks. The mesh checks need
Python 3. See [precision limits](../../libs/render/rdna_mesh/README.md).
