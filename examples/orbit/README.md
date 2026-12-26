# Periapsis

Periapsis follows the courier Peregrine through a rotating station as a
service module ruptures. The 25-second short and the eight-gate flight
game share the [world](../../libs/scene/world.flex), [device](../../libs/render/rdna.flex),
geometry, lights and materials. The CPU programs, compute kernels, film
titles and stereo score are ordinary Flexscript.

For a second scene in the same engine, try [Tidekeeper](../tide/README.md).
It combines water, brass grains and silk with generated glTF materials.

## First frame

Run these commands from the repository root. They build only the film
program and its kernels. The scene runs headlessly from source.

```sh
examples/orbit/build.sh build/orbit orbit
build/orbit/orbit --time 1700 --width 1440 --height 604 --samples 12 \
    --depth 3 --shutter 165 --denoise 2 --capture build/orbit/approach.png \
    --exr build/orbit/approach.exr --compress-exr
```

Add `--variance` for sample variance filtering of reflections and direct
lighting. It can also be used with shutter or spectral sampling. Select
one of `--learned` and `--variance` at a time.

For a fast framing pass add `--raster` and omit the EXR options. For a
new project start with [minimal.flex](minimal.flex) and the [renderer
guide](../../libs/render/path/README.md). To follow the full shot from the
command line through the GPU, start at [orb_picture](main.flex), then
[orb_sample](project.flex), [orbit_scene](world.flex) and
[path_sample](../../libs/render/path/renderer.flex).

### Record an MP4 directly

Use an `.mp4` capture path for a silent H.264 movie. The renderer submits
each resolved frame to the [Flexscript encoder](../../libs/video/README.md#native-h264-export).
This works in both raster and path-traced modes, without an external video
encoder or intermediate image files. The Orbit build includes a
[capture kernel](../../libs/video/README.md#capture-from-an-rdna-surface)
that converts the display surface to BT.709 4:2:0 before readback.
If the kernel is unavailable, the encoder converts RGBA8 on the CPU.

```sh
build/orbit/orbit --raster --time 5600 --grid 32 --width 960 --height 400 \
    --fps 24 --frames 72 --capture build/orbit/preview.mp4
build/orbit/orbit --time 3200 --width 1280 --height 536 --fps 24 --frames 120 \
    --quality 2 --grid 96 --samples 24 --depth 3 --shutter 165 --denoise 3 \
    --qp 19 --keyint 48 --capture build/orbit/rupture.mp4
```

MP4 capture starts at time zero unless `--time` or `--start` is set.
Use even dimensions. The defaults are QP 19 and an IDR every 48 frames.
Lower `--qp` to retain more detail. Use `--keyint 1` for independent frames.
Choose a separate render for raw or EXR output. The full film assembly
workflow below also handles the score, closing titles and 10-bit delivery.

### Choose what to build

`examples/orbit/build.sh DIR TARGET...` builds the requested executables
and their device programs. Omitting all target names builds the complete
set. Subsequent builds leave unrelated binaries in the directory alone.

| Targets | Purpose |
| --- | --- |
| `minimal`, `kernels` | Small standalone program or only the shared render modules for your own host |
| `orbit`, `game` | Film renderer and playable flight trial |
| `grade`, `export` | Composite saved EXRs on the CPU or export assets and evaluated scenes |
| `layers` | Export a complete editable shot with the live simulation, two rings, flight paths and sky |
| `breach` | Replay the saved impact from another camera with just the shared rendering kernels |
| `pack-impact` | Trim an exported shot for the game on the CPU |
| `tidekeeper`, `tide-bake` | Second film and its CPU simulation baker |
| `tide-export` | Export the observatory GLB and camera poses on the CPU |
| `score`, `titles`, `flight-score`, `tide-score` | Offline audio and title generation |
| `farm` | Shared-filesystem worker and job controller |

The [game](game.flex) imports the shared renderer and [flight model](flight.flex)
directly. The film draws the [world](world.flex) at times set by the
[cut list](sequence.flex) and the [simulation](damage.flex). To change a
shot, edit the camera and actor keys in Flexscript or load a saved
[`.cine` timeline](#direct-and-edit).

### Requirements

- Linux x86-64, a Radeon reporting **gfx1201** through ROCm HSA, access
  to the render node and `/dev/kfd`. The development machine used an
  RX 9070 XT. There is no OpenGL context or HIP compiler in this path.
  The tree retains its separate APIs for existing applications.
- A full Flexscript compiler. [compiler.sh](compiler.sh) accepts
  `FLEX_SEED=/path/to/flexscript`, uses the bootstrap's erased source for
  older seeds, then compares two self-hosted stages. `FLEXSCRIPT` skips
  that step when pointing to a compiler already built from this checkout.
  Build into a different directory with `examples/orbit/build.sh DIR`.
  In that case pass `--kernels DIR/` to programs using the GPU.
- The [image codecs](../../libs/image/README.md) use libpng16 for PNG,
  libturbojpeg for JPEG and libwebp for WebP. Interactive presentation uses
  SDL3 software surfaces, FreeType, Fontconfig and HarfBuzz. On Wayland,
  [presentation](../../libs/gui/sdl3-surface.flex) sends the completed image
  to the compositor via shared memory with libwayland-client 1.20 or newer.
  SDL owns the window and input. Install Open Sans for matching text.
  Physics checkpoints use libzstd. Reading ZIP
  OpenEXR uses libz. Headless rendering requires no display server.
- The optional multi-format film assembly uses Bash, coreutils, flock, FFmpeg and ffprobe with
  FFV1, libx264, libx265 and AAC. Blender, Python and OpenColorIO are
  optional interchange, color baking and validation tools.

## Fly the same world

```sh
examples/orbit/build.sh build/orbit game orbit
build/orbit/game --record build/orbit/take.fxrp
build/orbit/game --playback build/orbit/take.fxrp --window
build/orbit/orbit --flight build/orbit/take.fxrp --rig wing --time 1450 \
    --width 1440 --height 604 --samples 12 --depth 3 --shutter 180 \
    --capture build/orbit/wing.png
```

Steer with **WASD** or the arrow keys, boost with **Space**, change camera
with **V**, switch lighting modes with **P**, restart with **R** and close
with **Esc**. The simulation runs at 120 Hz. The default game display uses
raster. Set a small `--width` and `--height` for responsive path previews.
Recordings contain control ticks and state checks. Restarting starts a
fresh take. The [take reader](take.flex) resimulates and checks each tick
before interpolating poses for the film shutter. Choose `chase`, `wing` or
`orbit`. File playback holds the first or last pose outside the recording.

For an unattended take, use

```sh
build/orbit/game --replay --record build/orbit/Peregrine.fxrp \
    --ticks 120 --capture build/orbit/finish.png
build/orbit/game --playback build/orbit/Peregrine.fxrp --ticks 5 \
    --capture build/orbit/Flight.mp4
```

An `.mp4` capture records the whole run, including the HUD. Use `--clean`
for just the scene. The game writes the MP4 index on stop, so a replay
can finish at the final gate or after a `--frames` limit. You can also use
`--capture` while flying and keep `--record` for the separate control log.
Live capture follows the 120 Hz simulation at one picture per `--ticks`
steps, repeating the latest view when multiple pictures are due. Encoding
is synchronous and can slow the game. For a smooth recording at a high
resolution, save a take first and capture it with `--playback`.

`--ticks` controls how many simulation steps pass per replay display
frame. It does not change the recorded tick rate. `--clean` removes the HUD.
Headless replay with `--raw` writes RGBA8 to stdout. At `--ticks 5` the
display is 24 fps and begins after tick 5. The matching film command starts
at `--start 1 --fps 24`. [The headless test](../../tests/orbit/headless.sh)
compares every pixel of the complete flight against the replayed raster film.

### Fly past the impact

The [optional impact](impact.flex) moves the service module beside gate
seven. It uses the [same cache](#play-the-impact-from-another-camera)
as the offline shot. With an exported `Layers` directory you can run

```sh
build/orbit/game --impact build/orbit/Layers --record build/orbit/crossing.fxrp
build/orbit/orbit --flight build/orbit/crossing.fxrp --impact build/orbit/Layers \
    --start 174 --fps 24 --samples 24 --shutter 165 --variance --capture build/orbit/flyby.png
IMPACT=build/orbit/Layers examples/orbit/replay.sh build/orbit/crossing build/orbit/crossing.fxrp
```

In the built-in run the first rupture occurs just after gate five. Slower
flights reach it later. The clip advances one second per six metres of
flight. Gate rules, controls and saved ticks are independent of this
visual effect. You can replay an older recording with or without it.
The comparison soundtrack adds a strike and a passing tone at the two
crossings. Resuming a comparison checks the recording, geometry, timeline
and field files before reusing completed shots.

Use `--impact-grid N` on the game or renderer and `IMPACT_GRID=N` on the
script for other grid sizes. The default is 96. Interactive play preloads
the poses before starting the game clock. The full example budgets up
to 919 MiB for this. A cache over 1.5 GiB or one quarter of device memory
is rejected for preloading. Offline playback reads on demand unless
given `--preload-impact`. A single capture with `--start N --fps 24` now
selects the same picture as a raw sequence starting at N. An explicit
`--time MS` adds a time offset.

### Pack the effect for another game

The [packer](pack-impact.flex) runs on the CPU. Give it a complete layer
export and a new destination directory. It preserves the solver times,
geometry, lights and three raw gas fields required by the game. It
omits the camera, stage, actors, sky and four optical grids. Both native
renderers evaluate the volume directly from the raw fields.

```sh
examples/orbit/build.sh build/orbit pack-impact game breach
build/orbit/pack-impact --input build/orbit/Layers --output build/orbit/Impact
build/orbit/game --impact build/orbit/Impact
build/orbit/breach --input build/orbit/Impact --frame 79 --raster --capture build/orbit/check.png
```

By default the source grid is 96³. For other sizes use `--grid` on
`pack-impact` and `breach`, and `--impact-grid` on `game` and `orbit`.
The original shot's frames 83–229 become frames 0–146. For example, the
new frame 79 is the old frame 162. The packer retains up to two seconds
of approach and one inactive pose after the final plume. Playback holds
the end poses. The compact directory replaces `Layers` in the game and
replay commands above.

### Render your recording

```sh
examples/orbit/replay.sh build/orbit/my-flight build/orbit/take.fxrp
```

Omit the second argument to fly the built-in pilot. The [replay script](replay.sh)
builds the game, film renderer and [soundtrack](flight-score.flex). It
exports `Game.mp4`, `Film.mp4` and a synchronized comparison in `Flight.mp4`.
The original recording, camera cut list and `Pursuit.wav` remain beside them.
Each gate triggers a sound on its recorded tick. The two engine tones
follow the forward and lateral velocities. At the end, both views hold
for 18 frames to let the final note ring out.

The [camera rigs](flight.flex) ease through the gate apertures and adjust
lens length to keep the courier framed. The [clearance test](../../tests/orbit/flight-camera.flex)
samples the eye-to-ship segment and the focal axis every millisecond.
It checks the built-in run. Other steering inputs can take a different path.

The comparison defaults to 1536 × 640 per view, a 165° shutter, 24 samples
and three bounces in film mode. Use `WIDTH`, `HEIGHT`, `QUALITY`, `SAMPLES`
and `DEPTH` for alternative settings. Repeating the same command validates
and reuses complete shots. A different recording or settings need a
fresh output directory.

To move the camera and craft into a compositor or DCC, use the same
recording with the CPU exporter.

```sh
examples/orbit/build.sh build/orbit export
build/orbit/export --flight build/orbit/take.fxrp \
    --usda build/orbit/Peregrine.usda --shot-usda build/orbit/Flight.usda \
    --abc build/orbit/Flight.abc
```

Open `Flight.usda` beside `Peregrine.usda` to see the animated model,
the camera changes from the comparison, both suns and the film gate.
The optional Alembic stream contains the posed hull alone. The export
starts on the first displayed picture at tick five. It ends on the last
recorded picture, before the sound tail. Use `--frames N` for a prefix or
`--rig chase|orbit|wing` for a single camera throughout. This mode uses
24 fps. Use `--world --flight FILE --time MS --glb FILE` for a static
snapshot including the gate geometry.

## Direct and edit

The full [cut list](sequence.flex) uses three physical rigs and 42
channels including courier pose, drive, damage retime and exposure. Save
and reload the edit independently of the model with

```sh
build/orbit/orbit --save-edit build/orbit/Periapsis.cine --time 1700 \
    --raster --capture build/orbit/edit.png
build/orbit/orbit --edit build/orbit/Periapsis.cine --time 6400 \
    --samples 12 --depth 3 --capture build/orbit/rupture.png
```

Use the [cinema API](../../libs/cinema/README.md) to edit the binary
timeline. A film sample is evaluated inside its frame's shot. Changing a
camera cut leaves the simulation clock and physical state independent.

## Import, export and grade

```sh
examples/orbit/build.sh build/orbit export grade
build/orbit/export --glb build/orbit/Peregrine.glb --usda build/orbit/Peregrine.usda \
    --mtlx build/orbit/Peregrine.mtlx --time 0 --frames 528 --fps 24 \
    --shot-usda build/orbit/Periapsis.usda --abc build/orbit/Peregrine.abc
build/orbit/export --world --quality 2 --time 6400 --glb build/orbit/Periapsis.glb \
    --vdb build/orbit/Plume.vdb
build/orbit/orbit --asset build/orbit/Peregrine.glb --time 1200 \
    --samples 12 --capture build/orbit/model.png
build/orbit/grade --input build/orbit/approach.exr --name Peregrine \
    --red 6800 --green 1850 --blue 460 --save-exr build/orbit/copper.exr \
    --capture build/orbit/copper.png
```

OBJ/MTL, glTF/GLB and [native Alembic caches](../../libs/assets/README.md#animated-alembic-meshes)
are mesh inputs. Add `--animation 0` for the first glTF clip or cached
mesh motion, or `--hdri environment.hdr --hdr-gain 4096` for a Radiance map.
The host samples skinning and morphs on the CPU and uploads a new tree for
each changed pose. [Export](export.flex) supports a static evaluated world,
an animated courier Alembic cache, USDA, MaterialX, GLB, OBJ and a density
VDB in local solver coordinates. To take the full animation into another
tool, use the [layer exporter](layers.flex) below.

The courier export runs on the CPU. Open `Periapsis.usda` with
`Peregrine.usda` beside it to recover the animated courier, camera, two
suns, lens and cuts over all 528 picture frames. The small shot layer
references the model once. The independent `Peregrine.abc` stream bakes
the vertices in world space at each frame. Both follow `--edit FILE.cine`
when supplied. The orbital background, plume and titles are separate.
Use `--world` for one evaluated world snapshot, which needs the RDNA kernels.
See the [shot API](../../libs/assets/README.md#animated-openusd-shots) for
exporting a camera from another game or film.

### Open the full scene in another tool

The [layer exporter](layers.flex) uses the same scene functions as the film.
It samples the centre of each exposure. This includes the negative lead-in
of the impactor, the retimed solver, both camera cuts and the final escorts.
The [baker](layer-cache.flex) saves values in simulation space. The
[OpenUSD stage](layer-stage.flex) places them in the Y-up world in metres.
Run from the repository root with a fresh destination for each edit.

```sh
examples/orbit/build.sh build/orbit layers score
build/orbit/layers --output build/orbit/Layers
build/orbit/score --output build/orbit/Return-Vector.wav
```

Open `build/orbit/Layers/Stage.usda` in a USD application. Keep the
directory together. The default sequence contains 528 picture frames at
24 fps. Add `--edit FILE.cine` to replace the cut list. For a short test,
use `--time 5400 --frames 9 --grid 24 --quality 1 --sky-size 256`. Time
is in milliseconds. Defaults are a 96³ solver grid, quality 2, a 4096 ×
2048 panorama and a 165° shutter. The shutter is metadata on the USD camera.

| File in the output directory | Contents |
| --- | --- |
| `Stage.usda` | Master layer. Adds the changing mesh to `Layout.usda` |
| `Layout.usda` | Two individually animated rings, fixed refinery, four reusable ice models instanced 184 times, escorts, exhaust curves, animated light, environment and plume |
| `Camera.usda`, `Peregrine.usda` | Animated camera and actor, two suns and referenced ship geometry |
| `Breach.usda`, `Breach.abc`, `Alloys.mtlx` | Equivalent mesh caches and material palette for the shell, impactor and incandescent fragments |
| `Gas/Plume_*.vdb` | Density, heat and fuel on the live grid plus extinction and three emission channels from the native volume shader |
| `Horizon.hdr` | Linear latitude/longitude bake of the planet, stars and moon |
| `Timeline.tsv` | Output and source clocks, solver time, rupture counts, energy, mesh sizes, active cell counts and exposure |

Blender users can also run the [optional assembler](blender.py). It imports
`Layout.usda`, attaches the Alembic stream with its animated face sets,
and creates editable camera, flight and ring keyframes. This avoids
Blender 5.2 dropping material assignments on USD topology changes.

```sh
blender --background --factory-startup --python-exit-code 1 \
    --python examples/orbit/blender.py -- build/orbit/Layers \
    --score build/orbit/Return-Vector.wav
```

Open `Layers/Periapsis.blend`. The score is optional. When moving the
project, keep it in the same relative location. The project includes the
picture edit through frame 527. Closing titles belong to the finished film.
These are baked samples. Re-run the Flexscript simulation to change the
physics. Procedural surface detail, filament shading, camera distortion,
subframe motion and the display grade can differ in other renderers.

### Play the impact from another camera

The [cached player](breach.flex) needs three pieces from the layer export.
Keep `Timeline.tsv`, `Breach.abc` and the `Gas` directory together. Build
just the player to use the cache without the simulation kernels.

```sh
examples/orbit/build.sh build/impact breach
build/impact/breach --input build/orbit/Layers --frame 162 --raster \
    --capture build/impact/preview.png
build/impact/breach --input build/orbit/Layers --frame 162 --layer all \
    --width 1280 --height 720 --samples 24 --depth 3 \
    --capture build/impact/shell.png --exr build/impact/shell.exr
```

Use the same `--grid` as the export. The default is 96. A shorter export
starts at frame zero even with a nonzero `--time`. In the standard cut
frame 131 contains the first rupture and frame 228 is the last plume.
Choose `--layer metal` to see the heated shell, impactor and incandescent
fragments, or `--layer plume` for the gas alone. The `all` view adds the
housing and its lights. Set `--angle` in degrees around the mount,
`--distance` in millimetres and `--focal` in micrometres. For a sequence,
add `--frames N --raw` and pipe RGBA8 to FFmpeg.

To place the effect inside an existing game, import
[breach-clip.flex](breach-clip.flex), open the clip once and seek before
drawing each new pose.

```flex
let clip=breach_open(directory,96);
h_assert(breach_seek(clip,162),"impact frame");
let mount=breach_put(world,clip,x,y,z,0,0,0,BREACH_ALL);
h_assert(mount,"impact geometry and fire");
```

The example uses a Q16 position in metres and three microradian rotations.
The effect appends 27 palette entries, a mesh instance and, when active,
one point light and the world's volume. `BREACH_METAL`, `BREACH_PLUME`
and `BREACH_LIGHT` are independent bits. The surrounding refinery is
specific to the example camera. Finish drawing before the next seek,
reset the world between poses, then call `breach_drop(clip)` before HSA
shutdown. This is a centre-sample cache. A cold seek rebuilds a triangle
tree and uploads the active fields. It does not resume or modify the solver.
For interactive use, `breach_budget(clip,first,count)` estimates the device
bytes for a range. Call `breach_preload(clip,first,count,limitBytes)` once
before the game starts. Warm poses share their existing GPU buffers on
every subsequent seek. Poses outside the range can still stream.
The [native replay test](../../tests/orbit/breach.flex) compares geometry,
lighting, gas and baked optical fields against a fresh simulation.

### Grade a saved exposure

The [grade command](grade.flex) uses the CPU and works on saved files.
`--pass` accepts `beauty`, `albedo`, `normal`, `motion`, `depth`, `direct`,
`indirect`, `alpha` or `matte`. Use `--name Peregrine` or `--object 65536`
to select the courier.
Exposure, glare and display LUTs apply to the preview. Use
`--display-lut` for an encoded display transform, or `--lut` for a
scene-linear look. The [compositor guide](../../libs/compositor/README.md)
describes OCIO baking, the node graph and deep merging.

## Render settings

| Option | Meaning |
| --- | --- |
| `--time`, `--start`, `--frames`, `--fps` | Start in milliseconds, additional absolute frame offset, count and rate. Explicit time zero starts the cut list. |
| `--samples`, `--depth`, `--denoise` | Paths per pixel, secondary bounces and 0–5 split-light passes. `--learned` selects the optional spatial model. |
| `--width`, `--height` | 1–8192 each and at most 16,777,216 pixels. Actual capacity depends on memory. |
| `--quality`, `--grid` | Scene geometry 0–2 and gas resolution 16–192 on each axis. |
| `--shutter`, `--exposure` | 0–360 degrees and Q12 gain, 4096 for unity. The default shutter angle is zero. |
| `--spectral` | Stratified 16-band paths. Set `--samples` to a multiple of 16. |
| `--exr`, `--acescg`, `--compress-exr` | Linear passes for one frame. Rec.709 by default, optional ACEScg and lossless RLE. `--exr-only` skips PNG. |
| `--deep FILE.exr` | Sorted first-surface points for RGB paths. Maximum 128 samples and 67,108,864 pixel-samples. |
| `--raw`, `--raw16` | Emit tightly packed RGBA8 or little-endian RGBA16 to stdout. Multiple frames require one of these. |
| `--temporal` | History weight 0–4096. Use a single sequential process for the shot. History resets at camera cuts. |

### Simulation restart and farm

```sh
build/orbit/orbit --time 6052 --grid 32 --samples 3 --shutter 165 --bake build/orbit/early.sim
build/orbit/orbit --time 6400 --grid 32 --samples 3 --shutter 165 \
    --resume build/orbit/early.sim --capture build/orbit/resumed.png
```

The checkpoint contains the solver state at the first shutter sample,
including the material history, rotating fragments, gas fields and fuel
feed. Use a matching grid, simulation setup, timeline and renderer version.
A future cache is rejected. The [farm](../../libs/farm/README.md) can
partition the shot at checkpoint boundaries and render PNG or EXR frames
with multiple workers. It requires a trusted shared filesystem. Local
multi-process tests do not qualify any specific network mount.

## Finish a film

```sh
WIDTH=960 HEIGHT=402 SAMPLES=4 DEPTH=2 GRID=48 QUALITY=1 \
    STILL_SAMPLES=8 examples/orbit/film.sh all build/orbit/workprint
examples/orbit/film.sh all build/orbit/film
```

The second command is the full render. Allow hours of GPU time and tens
of gigabytes of free disk. [film.sh](film.sh) freezes a runtime and hashes
the kernels and renderer. It validates one second of lossless negative at
a time. Repeat the same command after interruption. Choose a new directory
for different settings or scene source. Modes `render`, `stills` and
`finish` also work independently.

The default cut is 528 camera frames at 3840 × 1608, 24 fps, 40 samples,
three bounces, a 165° shutter, quality 2, a 96³ gas grid and three
denoising passes. The four stills use 128 samples, four bounces and a
24° shutter. [titles.flex](titles.flex) adds three seconds of titles.
[score.flex](score.flex) synthesizes the 48 kHz stereo score.
[finish.sh](finish.sh) handles the following outputs.

| File in the chosen directory | Contents |
| --- | --- |
| `Periapsis.mp4` | H.264 playback up to 1920 pixels wide, AAC |
| `Periapsis-10bit.mp4` | Full-size 10-bit HEVC, AAC |
| `Periapsis-master.mkv` | Full-size lossless FFV1, 16-bit display RGB, 24-bit PCM |
| `Return-Vector.wav` | Stereo score |
| `approach`, `rupture`, `transit`, `departure` | PNG stills and linear multilayer EXR files |

## Implementation and checks

| Area | Source and scope |
| --- | --- |
| 1. Shared renderer | [RDNA device](../../libs/render/rdna.flex), [game bridge](../../libs/game/rdna.flex), [rasterizer](../../libs/render/raster/README.md) |
| 2. Path tracing | [Wavefront integrator](../../libs/render/path/README.md), GGX, MIS, reflection, refraction, spectral paths, subsurface and caustics |
| 3. Light and lens | [Optics](../../libs/cinema/camera.flex), [trained denoiser](../../libs/render/learned/README.md), [materials](../../libs/render/materials/shade.flex) |
| 4. Geometry and import | [Assets](../../libs/assets/README.md), [fields, sculpting, refinement and fracture](../../libs/geometry/README.md) |
| 5. Structural mechanics | [FEM](../../libs/physics/continuum/README.md), [rigid contacts](../../libs/physics/structure.md), [particles](../../libs/physics/particles/README.md) |
| 6. Thermal effects | [Gas](../../libs/physics/fluids/README.md), [coupling](../../libs/physics/coupled.flex), [module damage](damage.flex) |
| 7. Animation | [Cinema](../../libs/cinema/README.md), [camera and actor channels](sequence.flex), [game recording](take.flex) |
| 8. Compositing | [EXR, color and graph operations](../../libs/compositor/README.md), [offline regrade](grade.flex) |
| 9. Distribution | [Farm](../../libs/farm/README.md), [coupled checkpoints](cache.flex) |

```sh
tests/orbit/run.sh
INTEROP=1 BLENDER=1 OCIO_TEST=1 FULL=1 tests/orbit/run.sh
```

The first command rebuilds and exercises the integrated engine. The
second adds independent OpenEXR and Blender decoders, OCIO comparisons
and all component suites. Install Python OpenEXR and NumPy for
`INTEROP=1`. The OCIO check uses `uv` with isolated script dependencies.
Set `WAYLAND_TEST=1` for [compositor readback](../../tests/orbit/wayland.py)
at 1×, 1.5× and 2× with Sway, grim and Python Pillow. This runs on
private headless displays and leaves the desktop session alone.
The [stage comparison](../../tests/orbit/layers.py) checks mesh positions,
per-face materials, volume placement and all three cell channels against
[a fresh live world](../../tests/orbit/layers.flex). The
[reopen test](../../tests/orbit/assembly.py) moves the project before
checking its external paths and animation in Blender 5.2 with OpenUSD,
OpenVDB and NumPy.

These are production tools with bounded models. The orbital scale, metal
properties, pressure and timing serve the shot. FEM failure removes whole
elements and debris contacts use proxies. The gas solver is low-Mach with
dense storage and sparse work. Liquid and grain solvers run on the CPU.
Packed linear channels saturate just below 16. A preview is single-sample
and omits the film's indirect transport. The project has been exercised
on one GPU model and with local workers.
