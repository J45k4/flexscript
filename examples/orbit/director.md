# Orbit replay director

Press **F10** while flying or watching a replay. Orbit immediately saves up
to the last 30 seconds of simulation by default. A shorter flight saves all
the action so far.
Keep flying. On normal exit the window closes, the game releases its render
buffers and the same process path-traces the movie. Leave the process running
until it reports the saved MP4. Another F10 refreshes the pending clip.

The default filename is `Orbit-<unix-time>-<pid>` in the working directory.
The three files share a name.

| File | Contents |
| --- | --- |
| `.fxrp` | Inputs and simulation checks, saved on F10 |
| `.cine` | Editable shot choices, source ranges and time ramps, saved before rendering |
| `.mp4` | Finished film with a clean image and synchronized stereo sound |

Use **F9** with `--instant-replay` for the existing compressed display recording.
F10 works independently, including while recording the HUD.

## Choose how much to keep

The windowed game keeps a rolling history of controls and simulation checks
in RAM. With the default settings, nothing is written or encoded until you
press F10. Set `--director-seconds` to a whole number from 1 to 120, or use
0 to disable the history buffer and the F10 shortcut.

```sh
build/orbit/game --director-seconds 10
build/orbit/game --director-seconds 60
build/orbit/game --director-seconds 0
```

The window counts simulation time at 120 ticks per second. Retries count,
and waiting at a missed gate or the finish adds no time. Slow motion can
make the movie longer and highlights can make it shorter. The setting
leaves `--record`, `--capture` and F9's `--replay-frames` unchanged.
Headless playback only buffers a director replay with `--director FILE.mp4`.
That option and `--director-at` require a nonzero window.

## Run a flight

From the repository root, build both targets with the shared RDNA4 kernels.
The game alone includes everything it needs for F10.

```sh
examples/orbit/build.sh build/orbit game director
build/orbit/game --director build/orbit/Flight.mp4 --director-preset hd
```

An explicit `--director FILE.mp4` also saves the final history on exit if you
never press F10. Give it a different filename stem from any regular flight
recording, playback input or screen capture. For a deterministic example,
save at the 180th displayed picture while the automatic pilot keeps flying.

```sh
build/orbit/game --replay --ticks 5 --director build/orbit/Pass.mp4 \
    --director-at 180 --director-preset draft
```

`--director-at` counts displayed frames starting at 1. This example saves
900 simulation ticks, or 7.5 seconds before editing. Adding
`--director-seconds 5` keeps the final 600 ticks at that point.
Restarts stay in the history as separate takes. A wrapped history retains
enough older input to reconstruct its first visible tick, then excludes
that preroll from the film. A single flight from its start uses the
original Orbit FXRP format. Replays with retries or hidden preroll wrap
checked FXRP runs in an `ORBTDIR1` stream for the default window or
`ORBTDIR2` for custom windows. The director opens either version without
needing the game settings.

## Choose shots after the flight

An existing `game --record` file works directly. Inspect the shot list and
save an edit without opening a GPU or a window.

```sh
build/orbit/director --flight build/orbit/Flight.fxrp --list \
    --save-edit build/orbit/First.cine
build/orbit/director --flight build/orbit/Flight.fxrp --edit build/orbit/First.cine \
    --cut 2 --rig wing --speed 50 --save-edit build/orbit/Second.cine --list
build/orbit/director --flight build/orbit/Flight.fxrp --edit build/orbit/Second.cine \
    --preset 4k --capture build/orbit/Second.mp4
```

Cut numbers start at 1. Omit `--cut` to change every shot. Choose `chase`,
`wing`, `orbit`, `crane` or `lead`. `--speed` sets constant playback to
20–400 percent and replaces the selected speed ramps. A camera-only change
keeps timing intact. The [cinema timeline](../../libs/cinema/README.md)
stores shot IDs 0–4 in that order. Source and output ranges are in
milliseconds. Leave a cut at each retry so a shutter samples a single take.

Automatic editing scores gate clearance, speed, bank, the station pass,
the finish and missed gates. The full edit preserves the action and eases
into slow motion around selected moments. Use `--highlights` when generating
a new edit for a shorter montage. `--start` is a zero-based output frame
and `--frames` limits the export without changing the saved timeline.

## Render settings

| Preset | Resolution | Paths per pixel | Secondary bounces |
| --- | --- | --- | --- |
| `draft` | 640 × 360 | 2 | 1 |
| `hd` (default) | 1280 × 720 | 6 | 2 |
| `film` | 1920 × 1080 | 12 | 3 |
| `4k` | 3840 × 2160 | 32 | 4 |

All presets use 24 fps and a 180° shutter by default. Override individual
settings with `--width`, `--height`, `--samples`, `--depth`, `--quality`,
`--fps`, `--shutter`, `--denoise`, `--variance` or `--exposure`. Use even
dimensions. A moving exposure needs at least two samples. `--no-lighting`
leaves the original lights in place and disables the additional edge light
and gate bounce. Reuse an optional `--impact DIR --impact-grid N` cache by
supplying it again when rendering a saved flight.

The [native encoder](../../libs/video/export.md) defaults to CPU H.264 with
three asynchronous slots. `--encoder rdna` selects compute H.264.
`--encoder vcn` uses the [fixed-function video engine](../../libs/video/vcn.md).
CPU and VCN accept `--codec h264|high|hevc|av1|hevc10` on supported
devices. For the same edit in [4K HDR10](../../libs/video/hdr10.md)
use `--preset 4k --codec hevc10` with the original `--flight` and `--edit`
files. The default
48 kHz AAC effects follow the edited engine thrust and gate passages. Use
`--silent` to omit them or `--audio FILE.wav` for a prepared soundtrack.
Prefix movie options with `--director-` in the game, for example
`--director-samples 12 --director-encoder rdna`. Run `director --help` for
the full option list. With a custom build directory, pass `--kernels DIR/`
to either program.

## Reproduce the flight and both edits

These commands use a Radeon with [VCN recording](../../libs/video/vcn.md)
and the native Flexscript tools. The first pass captures gameplay at 60 fps
and saves the simulation separately. The director can render it again from
any camera without decoding the gameplay video. Both films are path-traced
on RDNA. VCN encodes the full HD film and Flexscript's CPU Main 10 encoder
compresses the 4K highlights.

```sh
d=build/orbit
examples/orbit/compiler.sh "$d/flexscript"
FLEXSCRIPT="$d/flexscript" examples/orbit/build.sh "$d" game director
"$d/flexscript" scripts/flexvideo-static.flex -o "$d/flexvideo-static"
"$d/game" --replay --ticks 2 --width 1920 --height 1080 --clean --sound \
    --record "$d/Orbit.fxrp" --capture "$d/Flight-60.mp4" \
    --encoder vcn --codec av1 --bitrate 20000000 --keyint 30 --async 4
"$d/director" --flight "$d/Orbit.fxrp" --save-edit "$d/Orbit.cine" \
    --preset film --encoder vcn --codec high --qp 17 --capture "$d/Periapsis-Full-HD.mp4"
"$d/director" --flight "$d/Orbit.fxrp" --highlights --list --save-edit "$d/Last-Light.cine"
"$d/director" --flight "$d/Orbit.fxrp" --edit "$d/Last-Light.cine" \
    --preset 4k --encoder cpu --codec hevc10 --qp 17 --capture "$d/Last-Light-4K-HDR10.mp4"
"$d/flexvideo-static" master "$d/Last-Light-4K-HDR10.mp4" "$d/Last-Light-4K-HDR10-Mastered.mp4"
```

The automated flight clears eight gates in 1,078 simulation ticks. The
full edit has six shots. The two highlights use crane and lead cameras.
To change the last shot, rerun the highlight render with
`--cut 2 --rig wing --save-edit build/orbit/Wing.cine` and a new output
path. For a quick preview, use `--preset draft --codec high` and skip the
last command. To encode the 4K highlights on the video engine, switch to
`--encoder vcn`. The two encoders make different compression decisions
even at the same QP. The offline [mastering pass](../../libs/video/hdr10.md#measured-light-levels)
measures the finished HDR pictures and updates the light-level metadata
while preserving the compressed pictures and sound.
