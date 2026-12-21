# Orbit Studio

Studio is an optional tool for inspecting lighting, posing objects and
scrubbing camera keys. The [game and films](../../examples/orbit/README.md)
can be built, authored and rendered independently. For a scene defined
entirely in code, start with [minimal.flex](../../examples/orbit/minimal.flex).

Orbit Studio edits a Y-up scene and its camera in a resizable SDL3 software
window. The host supplies the viewport image and picking IDs. The editor draws
the selection outline, handles, text, controls and timeline on the CPU. It
creates no SDL renderer or OpenGL context. On Wayland, the same
[software presenter](../gui/sdl3-surface.flex) as the game submits
shared-memory buffers to the compositor through libwayland-client 1.20+.

![Orbit Studio editing a keyed moon in the standalone CPU demonstration](../../tests/studio/editor.png)

The screenshot uses the [test renderer](../../tests/studio/demo.flex). Its
planets, rings and spacecraft are a demonstration of the callback interface.
The integrated host chooses how to render its own orbital background.

## Open Periapsis on RDNA4

```sh
examples/orbit/build.sh build/orbit editor grade
build/orbit/editor --sample --scene build/orbit/Periapsis.studio \
    --samples 12 --depth 3 --render-to build/orbit/Plate
```

The [Orbit host](../../examples/orbit/editor.flex) generates the editable
inbound shot when the file is absent. Existing files are loaded intact.
Use a fresh filename with `--asset model.glb` to frame an imported mesh.
Track kind 4 refers to a host mesh. Supply the asset again on subsequent
editor and film invocations. Without an asset the host uses Peregrine.
The [example guide](../../examples/orbit/README.md) also covers the
separate three-cut film timeline and live game recording.

**P** switches between raster and progressive path tracing. Start with
`--path` to open a path-traced view. Motion and playback temporarily use
raster. Changes to time, pose or dimensions restart sampling. Hovering
and selection preserve the running mean. Use `--samples`, `--depth`,
`--denoise`, `--exposure`, `--variance` or `--learned` to set the path quality.

**F12** or **Render** pauses playback and renders a clean still, one sample
per event poll. Escape or another press cancels. A camera drag or changed
pose also cancels the in-progress still. The host writes a PNG and an RLE
multilayer EXR, free of selection markers, to `PREFIX-<milliseconds>`.
The prefix defaults to the project path. Repeating the same output name
replaces that still. `--scale 1..4` multiplies each preview dimension,
default 2. A file render evaluates the keyed shutter at the playhead
and samples motion over that interval at the timeline's 24 fps. Object
names in the matte include the track number, for example `T01.Peregrine`.
Deleting a track compacts subsequent indices.

```sh
build/orbit/editor --scene build/orbit/Periapsis.studio --time 1700 \
    --snapshot --scale 1 --samples 8 --render-to build/orbit/Plate
build/orbit/grade --input build/orbit/Plate-1700.exr --pass matte \
    --name T01.Peregrine --capture build/orbit/ship.png
```

`--capture FILE.png` saves the entire UI headlessly. Add `--path` for a
converged preview. `--snapshot` saves the clean still headlessly. You can
combine both flags. Add `--camera` to show the lens settings. The default
headless canvas is 1440 × 864.

Select an object and press **D** or **Focus** to place the focal plane
through its origin. A pinhole automatically opens to f/2.8 for this action.
Press **C** to inspect roll, focus in metres, aperture and shutter angle.
Zero focus tracks the target. Zero aperture selects a pinhole. **P** shows
the depth of field on a static pose. **F12** includes motion blur. The
offline renderer uses the same keyed shutter unless `--shutter` overrides it.

## Link several animated meshes

Keep the meshes and their dependencies in the project directory or a
subdirectory. The following commands append two tracks. Each call checks
all linked files before saving. An error leaves the previous file intact.

```sh
mkdir -p build/orbit/shots/assets
cp tests/assets/fixtures/{concave.obj,finishes.mtl,pose.gltf} build/orbit/shots/assets/
build/orbit/editor --scene build/orbit/shots/mix.studio --attach assets/concave.obj
build/orbit/editor --scene build/orbit/shots/mix.studio --attach assets/pose.gltf --clip 0
build/orbit/editor --scene build/orbit/shots/mix.studio
```

Drag a file from the project directory into the window to add a track.
Paths are relative UTF-8 strings of at most 255 bytes. Parent traversal
and symlinks are rejected. OBJ is static. A glTF or GLB uses the bind
pose unless `--clip` selects a zero-based animation. Flexscript Alembic
caches default to clip 0. A track's speed can be zero or negative. Its
offset is in seconds in the inspector and milliseconds in the API.

[links.flex](links.flex) supports up to eight optical material overrides
per mesh while retaining embedded maps. Instances at the same source
pose share a [GPU upload](../render/rdna_tracks.flex). Their transforms,
material changes and EXR mattes are independent. Linked lights support
point and directional emission, size and optional photon targeting.
See [Tidekeeper's project builder](../../examples/tide/project.flex).

## Run the standalone demonstration

From the repository root, run

```sh
tests/studio/test.sh
cp build/studio-test/sample.studio build/studio-test/my-shot.studio
build/studio-test/studio build/studio-test/my-shot.studio
```

The test builds with `build/flexscript-rt`, runs with SDL's dummy video driver
and regenerates `build/studio-test/sample.studio` and
`build/studio-test/editor.png`. Edit a copy of the generated sample to keep
changes across test runs. A new path starts an empty object list with the
orbital background enabled. Press **B** for a blank background and **Home**
to reset the camera for that view.

The native Linux x86-64 build uses SDL3, Fontconfig, FreeType and HarfBuzz.
The fixture uses libpng16 for the screenshot. The editor requests Open Sans
and a monospace font through Fontconfig. Font substitution can change text
metrics between machines. Headless checks compare two renders on the same
host and require every sample object to produce picking IDs. They also cover
input through the SDL queue, software presentation, resizing and scaled
picking, edits, interpolation, history, bounds and file rejection.

## Animate a shot

1. Select an object in the viewport or scene list. Select the camera with
   **C**. Use **F** to frame a selected object.
2. Position the playhead and press **K** to set a key for that track. Before
   the first key, edits apply to the entire clip.
3. Scrub to a new time and change a value or drag a handle. Once a track has
   a key, edits automatically insert or update a full pose at the playhead.
   This also applies to camera navigation on a keyed camera.
4. Drag a gold diamond to retime it. The lower lane shows keys across all
   tracks. A key cannot overwrite a different key by dragging. **Shift+K**
   removes the key at the playhead. Removing the last key keeps its pose.
5. Press **Space** to preview. The time display reads minutes, seconds and
   frames at 24 fps. Click the seconds field beside the key controls to set
   a duration of 1–600 whole seconds. Move or remove later keys before
   shortening the clip.

Interpolation is linear per channel, including Euler rotations, colors,
light intensity, camera target, orbit, elevation, distance and focal length.
The lens interpolates relative aperture (1/N). A focus key adjacent to an
automatic one interpolates from the corresponding target distance.
Values hold before the first key and after the last one. Angles can pass
through multiple turns. The playhead and callback use integer milliseconds.

## Controls

| Task | Mouse or key |
| --- | --- |
| Select | Click an object or list row. Click empty space for the camera. Double-click to frame. Tab or Shift+Tab cycles tracks. |
| Navigate | Right drag or drag empty space to orbit. Middle drag or Shift+right drag to pan. Wheel to dolly. |
| Transform | Q selects, W moves, E rotates and R scales. Drag an object or a colored axis. Press X, Y or Z during the drag to constrain it. |
| Adjust values | Drag a field or use the wheel over it. Hold Shift for fine control. Click to type, Enter to accept, Esc to cancel. |
| Add or remove | 1 adds a sphere, 2 a box, 3 a point light and 4 a mesh in enabled hosts. Delete removes the selected object and its keys. |
| Organize | F2 renames the selected object. Ctrl+D duplicates its current pose as a static object. Scroll over the list to reach more rows. |
| Camera | C opens the camera inspector. Home resets the view. F frames the selection. |
| Background and quality | B toggles the orbital scene. H halves preview dimensions while preserving picking. |
| Playback | Space plays or pauses. L toggles looping. Left and Right step one frame. Ctrl+Home and End jump to the clip ends. |
| Keyframes | K sets a key. Shift+K removes one. [ and ] step between keys on the selected track. |
| History | Ctrl+Z undoes. Ctrl+Y or Ctrl+Shift+Z redoes. A full drag occupies one history entry. |
| Files | Ctrl+S saves to the path passed by the host. Ctrl+O reloads it. Closing and reloading prompt before discarding edits. |
| Help and exit | F1 opens shortcuts. Esc cancels an active gesture or dialog, otherwise requests close. Ctrl+Q requests close. |

The editor supports 32 objects plus the camera, 512 full-pose keys across all
tracks and 64 changes of undo history. Names accept up to 31 printable ASCII
bytes. Positions use metres, inspector rotations use degrees and RGB fields
use 0–255. Metallic and roughness range from 0 to 1. Emission and point-light
intensity accept 0–256 by typing. Their sliders cover 0–4 and 0–32 respectively
for finer adjustment. Camera lenses cover 12–240 mm.

## Host integration

Import [editor.flex](editor.flex) and define the following function in the
host. Keep the fixture out of the host's imports.

```flex
fn orbit_preview(context,state,rgba,ids,w,h)
```

Call `studio_run(context,path)` on the main thread. The editor borrows the
context and zero-terminated path until it returns. A null or empty path uses
`untitled.studio`. An existing invalid file fails at startup. The loop
returns 0 after a normal close and 1 on startup or window failure. Run one
editor window at a time.

Each redraw calls the host once. Fill both buffers synchronously with
top-to-bottom tightly packed rows. Write four bytes R, G, B, A per pixel and
one little-endian 64-bit picking word per pixel. ID 0 means background.
ID `i+1` means the object returned by `studio_object(state,i)`. Rebuild the
mapping each frame because deletion compacts the object list. Preview
dimensions follow the viewport up to 960 × 600. Use the actual `w` and `h`
on every call. Return 1 when both buffers are ready. A failure displays an
unavailable preview, disables picking and leaves the rest of the UI usable.

| Read-only getter | Result |
| --- | --- |
| `studio_time(state)` | Current integer milliseconds |
| `studio_showcase(state)` | 1 to include the host orbital scene, 0 to omit it |
| `studio_count(state)` | Number of editable objects, excluding the camera and backdrop |
| `studio_object(state,index)` | Borrowed pointer to 16 evaluated i64 words, zero for an invalid index |
| `studio_camera(state)` | Borrowed pointer to eye XYZ and target XYZ in Q16, then focal length in thousandths of a millimeter |

The camera orbits its target with Y up. Its default eye has positive Z.
A 24 mm vertical sensor gate matches the editor's view-plane panning and
framing calculations. Enable `STU_OPTICS_ENABLED` before loading files to
use camera words 8–11 for roll, focus, aperture and shutter. The separate
getters `studio_roll`, `studio_focus`, `studio_fstop` and `studio_shutter`
return microradians, Q16 metres, Q16 f-number and millidegrees. Older files
have zero values in all four fields.

| Object word indices | Meaning |
| --- | --- |
| 0 | 1 sphere, 2 box, 3 point light, 4 host mesh when `STU_MESH_ENABLED` is set |
| 1–3 | Position XYZ, signed Q16 |
| 4–6 | Rotation XYZ, signed microradians |
| 7–9 | Scale XYZ, positive Q16 |
| 10–12 | Base or light RGB, Q12 |
| 13–15 | Metallic, roughness and emission, Q12. Point lights use emission as intensity. |

For a noninteractive consumer, import [files.flex](files.flex) alone. Allocate
with `studio_new()`, call `studio_load(state,path)`, sample with
`studio_seek(state,milliseconds)` and the getters, then release with
`studio_free(state)`. Both `studio_load` and `studio_save` return 1 on success.
Treat returned object and camera pointers as borrowed for the current sample.

For progressive hosts, set `STU_TRACE_ENABLED`, `STU_TRACE_DEFAULT` and
`STU_TRACE_SAMPLES` before opening the UI. The transient fields in
[scene.flex](scene.flex) carry the mode, target, progress and still request.
[orb_view_step](../../examples/orbit/viewport.flex) implements the callback.
The event loop polls between samples and sleeps on convergence or failure.
These settings are local to the window and do not enter history or files.

## Project files

Version 1 uses little-endian 64-bit words. Its 32-byte header contains
`FLXSTU1` followed by a zero byte, an FNV-1a checksum of everything from byte
16 onward, playhead time and selected track. The document has a 64-byte
header, 33 fixed 160-byte tracks and a sorted array of 144-byte keys.
Track 0 is the camera. Each track stores a 128-byte base pose and a zero-padded
32-byte name. Each key stores track ID, time and a full 128-byte pose.
[scene.flex](scene.flex) defines the camera's internal orbit representation.

Enabling links upgrades the document to `FLXSTU2`. It inserts 32 fixed
800-byte records before the keys. Each record belongs to the track with
the same number. The same 512-key limit applies in both versions. Hosts
reading linked documents set `STU_LINK_ENABLED` and `STU_MESH_ENABLED`
before loading. Plain documents continue to save in version 1.

Loading validates the entire file in separate storage before replacing the
active document. It checks lengths, checksum, ordering, track IDs, names and
value ranges. Saving writes and syncs an exclusive temporary file beside the
destination, then renames it into place. A failed save keeps the previous
file. Undo history, transient gestures and renderer resources stay in memory.
