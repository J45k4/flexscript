# Tidekeeper

Two fountains meet on a gilt celestial globe. Brass grains fall onto the
crown as a silk banner lifts at the edge of the frame. The water, grains
and banner are three independent physical experiments. They share the
same clock, lens, lighting, renderer and coordinate system.

## Render it

From the repository root, build the shared [game and film tools](../orbit/README.md).
The GPU path requires Linux x86-64, HSA and a gfx1201 Radeon. A display
server is optional. The shot and camera are ordinary Flexscript functions.

```sh
examples/orbit/build.sh build/orbit tidekeeper grade
build/orbit/tidekeeper --time 466 --shot dial --width 960 --height 540 \
    --samples 16 --depth 6 --variance --capture build/orbit/clock.png
```

The following settings produce the 4K wide view and the three portable
models from the same instant. Expect a long render. Use smaller dimensions
and fewer samples when exporting geometry for inspection.

```sh
mkdir -p build/orbit/tide
build/orbit/tidekeeper --time 466 --shot dial --width 3840 --height 2160 \
    --samples 192 --depth 8 --variance --cell 10 --photons 131072 \
    --capture build/orbit/tide/Tidekeeper.png --exr build/orbit/tide/Tidekeeper.exr \
    --glb build/orbit/tide/Meridian.glb --water-glb build/orbit/tide/Water.glb \
    --clock-glb build/orbit/tide/Tidekeeper.glb
```

The companion stills use two more lenses at the same instant. The crown
traces dispersive paths through the overlapping jets. The basin view uses
the three-channel integrator for a clean view of the metalwork through
the water.

```sh
build/orbit/tidekeeper --time 466 --shot crown --width 3840 --height 2160 \
    --samples 1024 --depth 8 --variance --spectral --cell 10 --photons 131072 \
    --capture build/orbit/tide/Crown.png --exr build/orbit/tide/Crown.exr
build/orbit/tidekeeper --time 466 --shot basin --width 3840 --height 2160 \
    --samples 512 --depth 8 --variance --cell 10 --photons 131072 \
    --capture build/orbit/tide/Basin.png --exr build/orbit/tide/Basin.exr
```

| Option | Effect |
| --- | --- |
| `--time 0..500` | Milliseconds since the nozzles opened. Each invocation integrates from rest |
| `--shot dial` | Front view of the clock with a 54.4 mm lens |
| `--shot crown` | 91.1 mm close view of the water hitting the sphere |
| `--shot basin` | High oblique view through a 61.4 mm lens |
| `--shot glide` | Animated seven-key camera rail with changing focus, roll, lens and aperture |
| `--cell 10..32` | Reconstruction spacing in millimetres. It changes the mesh resolution, leaving the particle simulation unchanged |
| `--photons 0` | Disable caustics. Use 256 to 1,048,576 to change the number of paths in the photon map |
| `--variance` | Filter with measured lighting variance. Useful for preserving fine specular reflections |
| `--learned` | Apply the trained spatial filter instead |
| `--denoise 0..5` | Number of indirect-light filter passes when neither optional filter is selected |
| `--spectral` | Trace 16 wavelength bands with dispersion in the water. Use a multiple of 16 camera samples |
| `--exposure 3800` | Display gain, with 4096 representing unity |
| `--raster` | Fast pinhole preview with screen-space refraction. Use PNG or `--raw` |
| `--cache DIR --frame F --frames N` | Read a baked sequence starting at zero-based frame F. The default origin is 2 ms with 4 ms steps |
| `--raw`, `--raw16` | Write tightly packed RGBA8 or little-endian RGBA16 to stdout. Multiple frames require raw output |
| `--blur` | Open, centre and close caches with equal samples per pose. Use a multiple of 3 samples, or 48 with spectral mode |
| `--save-edit FILE`, `--edit FILE` | Save or replace the glide camera rail. Key times are simulation milliseconds |

The [multilayer EXR](../../libs/compositor/README.md) includes object
mattes called `Meridian`, `Water` and `Silk`. Extract one without rendering
another camera sample.

```sh
build/orbit/grade --input build/orbit/tide/Tidekeeper.exr --pass matte \
    --name Water --capture build/orbit/tide/water-mask.png
```

## Render the slow-motion shot

The [CPU baker](bake.flex) can run separately from the GPU. It writes one
Alembic stream per material group and a text frame index with time and
triangle count. Each of the 125 frames represents four milliseconds of
simulation. At 24 fps the shot lasts 5.208 seconds.

```sh
examples/orbit/build.sh build/orbit tide-bake tidekeeper
cache=build/orbit/tide/motion
BLUR=1 examples/tide/bake.sh "$cache"
build/orbit/tidekeeper --cache "$cache" --frame 108 --shot glide \
    --width 960 --height 540 --blur --samples 9 --depth 5 --variance \
    --save-edit "$cache/Glide.cine" --capture "$cache/Glide.png"
examples/tide/film.sh all build/orbit/tide/film "$cache"
```

Budget about 5 GiB for the nine motion archives at 10 mm cell spacing.
Without `BLUR=1`, [bake.sh](bake.sh) writes only the central poses, enough
for inspection or interchange. Use `OUTER_ONLY=1` to add both other poses
later. A 270° shutter spans 3 ms of simulated time. [main.flex](main.flex)
samples the midpoints of three equal intervals, at −1, 0 and +1 ms from
the centre. It reuses each pose and its photon map for one third of the
paths. Changing topology never requires vertex interpolation.

[film.sh](film.sh) freezes the program and device modules, hashes all nine
archives and validates five frames of lossless negative at a time. Repeat
the same command to resume. Use another output directory after changing
the shot or render settings. Defaults are 1920 × 1080, 42 paths per pixel,
six bounces, 32,768 photons per pose and variance filtering. Use
`render` for the negative alone or `finish` to assemble an existing negative.

The [score](score.flex) maps individual brass and liquid impulses to the
slow-motion clock. The finish writes `Escapement.wav` in 24-bit stereo,
`Tidekeeper.mp4` in H.264, `Tidekeeper-10bit.mp4` in HEVC and
`Tidekeeper-master.mkv` in lossless 16-bit display RGB with PCM sound.

## Bring it into another scene

The clock GLB includes the machined case, raised numerals, atlas, water
and grains. It excludes the room, banner, lights and camera. The globe
file keeps the three embedded PBR maps. The water file uses
`KHR_materials_transmission` and `KHR_materials_ior`. All three files
contain evaluated static geometry in metres.

```sh
examples/orbit/build.sh build/orbit orbit
build/orbit/orbit --asset build/orbit/tide/Tidekeeper.glb --time 347 \
    --width 1280 --height 768 --samples 24 --depth 6 --variance \
    --capture build/orbit/tide/turntable.png
```

### Optional portable project

The centre cache also works as the root of a portable project. Use
`--case-glb` to separate static hardware from the moving globe, spray,
grains and silk. The [project writer](project.flex) adds the room, three
lights and 125 camera poses. Keep the GLBs and centre Alembic files
beside the project. The two outer shutter directories are only needed
for the native three-pose exposure.

```sh
examples/orbit/build.sh build/orbit tidekeeper tide-project tide-score
p=build/orbit/tide/motion
build/orbit/tidekeeper --cache "$p" --frame 116 --raster --shot glide \
    --capture "$p/Preview.png" --case-glb "$p/Case.glb" --glb "$p/Meridian.glb" \
    --save-edit "$p/Glide.cine"
build/orbit/tide-project --output "$p/Tidekeeper.studio" --edit "$p/Glide.cine" \
    --hall-glb "$p/Observatory.glb" --camera "$p/Glide.tsv"
build/orbit/tide-score --output "$p/Escapement.wav"
```

Open the document with [Studio](../../libs/studio/README.md) or render it
with `build/orbit/orbit --scene "$p/Tidekeeper.studio"`. The optional
[Blender assembly script](blender.py) packs the GLB textures, points to
relative caches and adds the camera and soundtrack. It has been checked
with Blender 5.2.2. Emitter powers and the procedural environment are
approximations in that application.

```sh
blender -b --factory-startup --python-exit-code 1 --python examples/tide/blender.py -- "$p"
blender -b "$p/Tidekeeper.blend" --python-exit-code 1 --python tests/orbit/blend.py
```

## Where to change the shot

- [solver.flex](solver.flex) feeds two SPH inlets every eight milliseconds,
  simulates contact with a stationary sphere, and integrates 504 spinning
  grains and a pinned 1,232-element shell. The grains and water interact
  with separate copies of the globe. They do not collide with each other,
  the armillary rings or the banner.
- [The simulation bridge](../../libs/physics/render.flex) converts the
  liquid field to a mesh with interpolated density-gradient normals,
  converts shell and solid surfaces with hot and cold material slots,
  and emits analytic spheres with stable IDs. Particle motion vectors
  are first-order velocity estimates. The still is an instantaneous
  sample without shutter blur.
- [atlas.flex](atlas.flex) generates a periodic 2048 × 1024 map for each of
  base color, roughness and metallic, and emission. [clock.flex](clock.flex)
  turns a bevelled cross section into the dial and constructs its Roman
  numerals. [observatory.flex](observatory.flex) assembles the scene,
  optical materials, camera positions and light cards.
- [main.flex](main.flex) chooses the device and exposure. It uses the same
  [RDNA API](../../libs/render/path/README.md) as Periapsis and the game.
- [motion.flex](motion.flex) defines the animated camera and reconstructs
  the cached particle spheres in their live analytic form. [The cache
  test](../../tests/orbit/cache.flex) compares each mesh with a live solve.

The pressure model is weakly compressible SPH. The reconstruction threshold
and particle spacing affect apparent volume and the thinnest jets.
The silk's render surface uses two Loop subdivision levels. The extra faces
do not participate in the shell solve. Glass uses the surface model of
the shared [path tracer](../../libs/render/path/README.md).
