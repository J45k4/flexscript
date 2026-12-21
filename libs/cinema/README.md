# Cinema

[cinema.flex](cinema.flex) evaluates signed keyframes, cuts, camera rigs and
skeletal poses in ordinary Flexscript. Playback is seekable and allocates no
per-sample memory. The application owns the render loop, shutter accumulation,
scene objects and meshes. No device or graphics context is required.

## First shot

This example assumes the source file is in the repository root. Adjust the
relative import when moving it. The camera moves from left to right, pushes
one metre towards the subject and pulls focus from two to six metres.

```flex
import "libs/cinema/cinema.flex";

fn main() {
    let q=65536;
    let edit=cine_sequence(CINE_RIG_CHANNELS,4,1);
    let cam=cine_camera();
    if !edit || !cam {return 1;}
    if !cine_rig_key(edit,0,0,-q,0,5*q,0,0,0,0,35000,0,2*q) ||
       !cine_rig_key(edit,0,1000,q,0,5*q,0,0,0,0,50000,0,2*q) ||
       !cine_key(cine_channel(edit,CINE_DOLLY),0,0) ||
       !cine_key(cine_channel(edit,CINE_DOLLY),1000,q) ||
       !cine_focus_pull(edit,0,0,2*q,1000,6*q) ||
       !cine_cut(edit,0,1000,0,0,1000,-1) {return 2;}

    let center=cine_frame_us(12,24,1);
    let shutter=cine_shutter_us(24,1,180000);
    let i=0;
    while i<4 {
        if !cine_camera_sample(cam,edit,center,shutter,i,4) {return 3;}
        // Render this camera with weight 1/4 in linear light.
        i=i+1;
    }
    cine_camera_free(cam);
    cine_sequence_free(edit);
    return 0;
}
```

[playback.flex](../../tests/cinema/playback.flex) shows a full in-memory save,
reload, speed ramp, reverse cut and animated character sharing the shutter.

## Tracks and motion

- `cine_track(capacity)` owns one scalar channel. `cine_sequence(channels,
  keys_per_channel, cuts)` owns a rectangular set of channels and a cut list.
  `cine_channel(edit,index)` borrows a zero-based track from it.
  `cine_capacity(track)` returns its slot count. `cine_copy_keys(dst,src)`
  copies whole tracks between standalone storage and sequence channels.
  Use a single-channel sequence to save a standalone track.
- `cine_key(track,ms,value)` inserts a sorted automatic key or replaces the
  entire key at that time, even at capacity. `cine_remove_key(track,ms)`
  deletes one. Failed edits return zero. Key and edit times are signed
  milliseconds in [−2147483647, 2147483647]. Values are signed i64.
- `cine_key_curve(track,ms,value,mode,in_rate,out_rate)` sets the interpolation
  and independent handles. Rates are value units per second. A key selects
  the segment to its right. A manual incoming handle also affects the cubic
  immediately to its left.
- `cine_value(track,ms)` and `cine_value_us(track,us)` hold the first and last
  values outside the range. Empty channels read as zero. `cine_velocity_us`
  gives the analytic derivative in units per second, using the right side at
  a key and zero during holds and beyond the last key.
- `cine_count(track)` and `cine_key_at(track,index)` expose the ordered keys.
  A borrowed key has five words holding ms, value, mode, incoming rate and
  outgoing rate. Reacquire record pointers after edits.
- `cine_key_xyz(edit,base,ms,x,y,z)` keys three adjacent channels together.
  `cine_motion_us(out,edit,base,us)` writes XYZ and XYZ velocity to 48 bytes.
  Velocities are relative to source time. For output-time motion use
  `cine_cut_motion_us(out,edit,base,cut,output_us)`. It multiplies the
  velocity by `cine_source_rate(edit,cut,output_us)`, the signed Q16 playback
  rate. A freeze yields zero velocity. Reverse playback uses the incoming
  tangent at an exact source key.

| Mode | Outgoing segment |
| --- | --- |
| `CINE_AUTO` | Monotone cubic Hermite. The smaller adjacent slope is used when signs agree. Extrema have zero slope. Two automatic keys form a line. |
| `CINE_LINEAR` | Constant velocity to the next key. |
| `CINE_HOLD` | Old value up to the exact time of the next key. |
| `CINE_HERMITE` | Cubic with authored tangents. Overshoot is allowed. |

Automatic curves use actual interval lengths. The common path keeps Q30
interpolation coefficients. Wide or very fast cubic segments use the existing
portable binary64 library, so intermediate results can lose low bits for
extreme i64 ranges. Exact key values are always returned at their timestamps.

## Editing and shutter

`cine_cut(edit,start_ms,end_ms,shot,source_in_ms,source_out_ms,warp)` inserts
or replaces an edit at its start. Each output interval includes its start
and excludes its end. Gaps are allowed, overlaps are rejected. Descending
source endpoints reverse playback and equal endpoints freeze it.

Use −1 for linear time. A warp is a channel index keyed in milliseconds
since this edit's start. Its value is a Q16 fraction between the two source
endpoints, clamped to [0, 65536]. An empty warp plays linearly. For a smooth
one-second speed ramp key 0 and 65536 at 0 and 1000 ms, both with
`CINE_HERMITE` and zero handles.

`cine_cut_count`, `cine_cut_at(edit,index)` and `cine_remove_cut(edit,start_ms)`
support editing. For playback, select `cut=cine_find_cut_us(edit,center_us)`
once per frame. A gap returns zero. `cine_shot(cut)` returns the application
shot ID. `cine_source_us(edit,cut,sample_us)` clamps to that cut before
retiming each sample. Use the resulting source time for the camera, actors,
lights and simulation. The convenience function `cine_camera_sample` treats
the shot ID as the first channel of its rig.

`cine_frame_us(frame,fps_num,fps_den)` uses the absolute frame index, including
for fractional rates like 24000/1001. `cine_shutter_us(num,den,angle_mdeg)`
accepts 0 through 360000 millidegrees. `cine_sample_us(center_us,duration_us,
index,count)` returns the midpoint of a zero-based stratum of a centred box
shutter. Average all strata in linear light. Frame rate terms and sample
counts must be 1 through 1000000. Invalid timing requests return zero.

## Camera and lens

`cine_camera()` returns an initialized camera. `cine_look(cam,ex,ey,ez,tx,ty,tz,
roll,focal,focus,fstop)` writes exactly 120 bytes and returns one. A coincident
eye and target or invalid lens leaves the previous pose unchanged. The
right-handed world uses Y up, one metre per unit and signed Q16 coordinates
(65536 per metre). Looking along −Z gives +X right and +Y up. Positive roll
rotates right towards up. A straight vertical view uses +X as its unrolled
right direction.

| Camera byte offset | i64 Q16 contents |
| --- | --- |
| 0 | Eye XYZ |
| 24 | Unit right XYZ |
| 48 | Unit up XYZ |
| 72 | Unit forward XYZ |
| 96 | Focal length divided by the 24 mm sensor height |
| 104 | Axial focus distance in metres |
| 112 | Aperture radius in metres, focal length divided by twice the f-number |

Roll is in microradians. The focal input is in micrometres (50000 for 50 mm)
on a 36 × 24 mm gate. Focus is a Q16 distance, with zero tracking the target.
The f-number is Q16, with zero selecting a pinhole. Focal length is limited
to 1 through 2000000 micrometres, f-number to 0 through 256 and each position
component to ±2^40 raw units. As with other Q16 lengths, radii smaller than
half a unit of precision round to zero.

`cine_project(out,cam,x,y,z)` writes 24 bytes of film X, Y and axial depth.
The film origin is the centre, +Y points up, and one unit is one sensor
height. The full gate spans ±0.75 horizontally and ±0.5 vertically. Points
on or behind the lens return zero. `cine_ray(out,cam,sx,sy,r2,angle)` writes
48 bytes of origin and unit direction. Draw the squared radius `r2` uniformly
in Q16 [0,65536] and the angle uniformly over a turn in microradians for
uniform aperture area. All aperture samples for a film point converge on
the same plane. This is a geometric thin-lens approximation.

`cine_exposure(iso,shutter_us,fstop)` returns a Q16 linear multiplier relative
to ISO 100 at 1/50 s and f/4. It scales with ISO and shutter time and inversely
with the square of the f-number. Metering requires a positive f-number,
ISO from 1 to 10000000 and exposure time from 1 to 1000000000 µs.
Pinhole renders can choose a separate exposure. The helper does no tone mapping.

## Camera rigs

Each rig occupies `CINE_RIG_CHANNELS` (11) channels starting at `base`.
`cine_rig_key(edit,base,ms,...)` takes the same ten values as `cine_look`
after its camera argument. It leaves the dolly channel independent.

| Channel offset | Meaning | Unkeyed value |
| --- | --- | --- |
| `CINE_EYE` (0–2) | World-space eye spline | (0,0,1 m) |
| `CINE_TARGET` (3–5) | Target spline or subject offset | (0,0,0) |
| `CINE_ROLL` (6) | Unwrapped roll | 0 |
| `CINE_FOCAL` (7) | Lens in micrometres | 50000 |
| `CINE_FOCUS` (8) | Focus distance | Track target |
| `CINE_FSTOP` (9) | f-number | Pinhole |
| `CINE_DOLLY` (10) | Travel along the view direction | 0 |

`cine_rig_us(cam,edit,base,us)` evaluates a world-space rig.
`cine_follow_us(cam,edit,base,us,x,y,z)` adds a moving subject to the target
spline. A positive dolly moves towards the target. Crossing it is rejected.
`cine_focus_pull(edit,base,start_ms,from,end_ms,to)` sets two positive focus
keys with flat tangents. Any existing keys inside the interval remain active.

## Rigid poses and skinning

`cine_pose_key(edit,base,ms,x,y,z,rx,ry,rz)` keys six channels. Angles are
unwrapped microradians around local X, Y and Z. Author full turns explicitly.
`cine_pose_us(out,edit,base,us)` and `cine_transform(out,x,y,z,rx,ry,rz)`
write the same 96-byte Q16 pose as a scene instance at `object+40`. It holds
translation XYZ then the three columns of Rz × Ry × Rx. `cine_point(out,pose,
x,y,z)` transforms a point into a 24-byte vector. Preserve previous transforms
in the caller if the renderer needs motion vectors.

Create a `cine_skeleton(capacity)` and append parents before children with
`cine_bind(s,parent,base,x,y,z,rx,ry,rz)`. The result is a zero-based bone
index or −1 on failure. Use parent −1 for a root and base −1 for a static
bone. Each animated bone evaluates its local bind times its six-channel
delta. `cine_skeleton_us(s,edit,us)` updates the hierarchy and skin palette.
`cine_bone_world(s,index)` and `cine_bone_skin(s,index)` borrow the resulting
poses. The first three world words can drive a tracking camera.

`cine_skin_vertex(out,s,vertex,weights,count)` blends one to four rigid
influences. Input and output have six words each, position XYZ then normal
XYZ. Each weight holds a bone index and a Q16 influence in [0,65536].
Weights are divided by their actual sum, which must be positive. Normals are
renormalized, with zero returned on exact cancellation. In-place use is safe.
This is Euler animation and linear blend skinning. Joint scale, inverse
kinematics and dual quaternions are outside this module. Skeletons support
up to 1024 bones with local translation components up to ±16384 metres.

## Persistence and ownership

`cine_packed_bytes(edit)` gives the required buffer size. `cine_pack(out,
capacity,edit)` returns the byte count. `cine_unpack(data,bytes)` validates
the whole input and returns an independent sequence. `cine_save(edit,path)`
and `cine_load(path)` are native Linux file wrappers. Saving writes an
exclusive sibling temporary file and renames it over the destination.
The format stores animation and edits. The application owns the mapping
of channel numbers to assets, bone binds and meshes.

The FCINE001 file consists of little-endian 64-bit words. Its five-word
header holds the ASCII magic, channel count, key capacity per channel,
cut capacity and active cut count. Each active cut uses the six arguments
after `edit` in `cine_cut` order. Each channel follows with a count and
its five-word key records. Capacities survive reload. Spare records and
pointers are omitted. Limits are 16384 channels, 1048576 allocated key
slots across all channels, and 65536 cuts.

Native owners call `cine_track_free`, `cine_sequence_free`,
`cine_camera_free` or `cine_skeleton_free` once for the matching allocation.
A channel belongs to its sequence. Borrowed keys, cuts and bone poses
must never be freed separately. Allocate output buffers in the caller.
The file and free helpers use Linux syscalls. The in-memory playback example
can use the lifetime of a Wasm instance or restricted VM.

## Sound and frame timing

Import [audio.flex](audio.flex) separately for offline stereo synthesis.
`score_track(frames)` owns an interleaved buffer with signed 64-bit left
and right accumulators at 48 kHz. Here a frame is a pair of audio samples.
There are exactly 2,000 pairs per 24 fps picture. The limit is one hour
per track, subject to available memory. Release each with `score_drop`.

- `score_mode` places a decaying resonance at a sample index. Attack uses
  samples, decay uses milliseconds, frequency uses millihertz and stereo
  pan ranges from −1024 to 1024. This gives impacts sub-frame timing.
- `score_tone` adds a pitch sweep with vibrato. `score_wind` adds filtered
  noise. Their start, duration, attack and release are in milliseconds.
- `score_room(dry,wet)` mixes damped stereo delays into a separate track.
  Mix the return with the dry signal and measure the peak before calling
  `score_save(path,track,peak)`. The writer rejects a smaller peak than
  the loudest sample and atomically replaces the destination with 24-bit PCM.

The [Periapsis score](../../examples/orbit/score.flex) follows the camera
edit. [Escapement](../../examples/tide/score.flex) replays the particle
solver and maps reaction impulses to the retimed audio clock. The
[delivery script](../../examples/orbit/delivery.sh) verifies frame counts
and compares the decoded master audio byte for byte with the original WAV.

## Checks

From the repository root run

```sh
mkdir -p build/cine-test
build/flexscript-rt tests/cinema/core.flex -o build/cine-test/core
(cd build/cine-test && ./core -v)
build/flexscript-rt tests/cinema/playback.flex -o build/cine-test/playback
build/cine-test/playback
build/flexscript-rt run --restricted --jit tests/cinema/playback.flex
```

The [suite](../../tests/cinema/core.flex) covers sorted insertion, cubic
derivatives, subframe sampling, edit boundaries, malformed files, basis
orientation, gate projection, physical aperture and exposure ratios, focus
convergence, binding, hierarchy evaluation and skinning.
