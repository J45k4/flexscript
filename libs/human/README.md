# Human characters

Use one [retained scene](../../docs/render.md#building-a-3d-application) for
different builds of the same character. A profile holds the appearance.
Each person has an independent joint hierarchy, controller and animation
clock. The SDK generates the geometry in Flexscript on native and Wasm
targets. It needs no model files, body scans or animation assets.

## Try Atelier

[Atelier](../../examples/render/atelier-scene.flex) is a fitting room for
four editable members of the Port Seta street cast. From a checkout or an installed SDK's
`share/flexscript` directory, use a current compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
mkdir -p build/render
flexscript examples/render/atelier-page.flex -o build/render/atelier-page
build/render/atelier-page --compiler "$(command -v flexscript)"
```

Open `build/render/atelier.html` directly. The page embeds the compiled
scene, the [SDK canvas adapter](../engine/web.js), its shaders and the
portrait thumbnails. It works offline. The browser chooses WebGPU, WebGL 2
or software according to the device and scene.

* Select **Kai**, **Leon**, **Mira** or **June**. Choose **Copy to** to make a variation
  in another slot. Choose **Vary build** to adjust the eight body measurements
  together, or change individual proportions in **Build**. The face, clothing,
  hair and equipment stay the same.
  **Lineup** keeps the four people on the same floor at the same scale.
  Undo and redo apply to the selected slot. **Reset character** restores
  that slot's original design. **Shuffle** replaces it with a seeded design.
* **Sheet** shows the full cast and Kai from behind. **Both sides** shows
  the selected person twice. The second view updates automatically.
  Try changing the print under **Gear** while looking at the back.
* **Face** and **Hair** move in for a portrait. Use **Face width** to narrow
  the cheekbones and **Jaw width** to taper the chin. Adjust the opening
  and spacing of the eyes separately. Turn to a three-quarter view to
  check the nose depth and the fit of glasses.
* Under **Outfit**, choose Courier, Rescue, Patrol or Market to dress the
  current character without changing their body, face or hair. Mix individual
  pieces, colours, a sling or tote, a utility vest and other equipment.
* Drag the picture to turn, scroll to zoom, or
  focus the canvas and use the arrow keys. The three light swatches change
  the environment. Click the renderer name to inspect frame statistics.
* Choose **Walk** or **Jog** to start a full-body preview in place, including
  on software devices. Drag the timeline to pause and inspect a pose.
  Space toggles playback when the canvas has focus. On software devices
  and with reduced motion enabled, **Idle** and **Wave** start paused.
* **Save character** downloads a `.human` profile. **Open** replaces the
  current slot after validation. **Code** exports a `.flex` function that
  builds the same character in an existing engine. The camera button saves
  a PNG of the current view. Press it again or Escape to cancel. Export
  profiles before closing the page to keep your edits.

For a native window and for headless captures use the [desktop example](../../examples/render/atelier.flex).

```sh
flexscript examples/render/atelier.flex -o build/render/atelier
build/render/atelier --live
build/render/atelier --person 1 --save build/render/leon.human --capture build/render/leon.png
build/render/atelier --load build/render/leon.human --vary 42 --save build/render/variant.human --capture build/render/variant.png
build/render/atelier --load build/render/leon.human --view 1 --photo --capture build/render/portrait.png
build/render/atelier --view 2 --width 1230 --height 830 --pose 2 --time 165 --stats --capture build/render/walk.png
build/render/atelier --view 3 --width 1800 --height 1013 --turn 0 --time 560 --photo --capture build/render/port-seta.png
build/render/atelier --person 3 --view 4 --turn 0 --capture build/render/turnaround.png
```

In the window, **1–4** select a person, **V** cycles views, **A** cycles
actions, **L** cycles lights, **H** changes hair and **T** changes the top.
**B** varies the build, **R** shuffles, **Backspace** resets, **S** writes `atelier.human` (or the
`--save` path) and **Esc** exits. Use the mouse or left and right arrows to
turn. Space pauses or continues the current clip. Flags `--person`, `--light`
and `--view` are zero-based. Views 0–4 are body, portrait, lineup, sheet
and both sides. `--time` is in milliseconds. Use `--seed 42`
for a reproducible variation. `--photo` uses `ENGINE_AUTO` and prints
the method the engine actually used.

## Make a variation

```flex
import "engine";
import "human";

fn main() {
    let e=engine_create(800,720,448,ENGINE_AUTO);
    if !e {return 1;}
    let first=human_create();
    let second=human_clone(first);
    let ok=first && second && human_height(second,1930) &&
        human_shoulders(second,465) && human_wear(second,HUMAN_HOODIE) &&
        human_place(first,-445,0,0,0) && human_place(second,445,0,0,0) &&
        human_attach(first,e) && human_attach(second,e) &&
        human_play(first,HUMAN_IDLE) && human_play(second,HUMAN_WAVE) &&
        human_step(second,340) &&
        engine_camera(e,0,1160,-4240,0,980,0,3520000,10,12000) &&
        engine_render(e);
    if ok {ok=engine_capture(e,"variation.png");}
    human_free(second);
    human_free(first);
    engine_close(e);
    return !ok;
}
```

Allow 210 scene nodes per person plus any props to accommodate the full
wardrobe as a character is edited. `human_attach(p,e)`
returns a movable group or zero on failure. Attaching twice fails. Use
`human_root(p)` to parent the whole person under another group. The
builder owns the joint hierarchy. Add children to it and move the root
through `human_place`. Deleting or reparenting individual joints breaks
the rig. `human_detach(p)` removes the hierarchy, including attached props,
and keeps the profile, placement, clip time and active transition. Reparent
props first if they should survive. Free
people **before** `engine_close(e)`.

`human_clone(src)` returns an unattached copy with fresh motion and
placement. For close variants, clone the same source for each person and
call `human_vary_build(copy,seed,125)`. The last argument limits the
change in thousandths of each slider's full range. At 125, height can
change by up to 81 mm. Values 0–1000 are accepted. Changes start from
the current measurements and stay inside their limits. Repeating an
edit on the same actor will compound it.

`human_copy(dst,src)` changes an existing person's design,
preserving its joints, camera, attached items, position and animation.
`human_generate(seed)` creates a new person. `human_seed(p,seed)` changes
the existing one. The local generator uses the low 32 bits of the seed.

## Custom geometry

Use `human_attach_rig(p,e)` to create the same 17 joint groups and motion
controller for a fitted character. It returns the root node or zero on
failure. The attachment skips the built-in body, face, wardrobe and
accessory meshes. Parent your own rigid meshes to `human_bone(p,joint)`.
Keep their local offsets in the joint's coordinate system. Clothing and
face sliders only generate geometry with the regular `human_attach`.
Changing body measurements refits the skeleton. Custom geometry needs its
own fitting logic to match a new shape.

For a mesh spanning two joints, call `human_sync` or `human_step`, then
read `human_joint_local(p,joint,out)`. Provide `HUMAN_FRAME_BYTES` bytes
for 13 signed 64-bit values. The first three are translation in millimetres,
the next nine are the three rotation columns in millionths and the last
is uniform scale in thousandths. The function returns zero for a detached
person, an invalid joint or a null output. `human_joint_parent(joint)`
returns the parent joint index, or -1 for the root or an invalid joint.
Reading these frames does not render the scene.

The [character likeness skill](../../skills/flexscript-character-likeness/SKILL.md)
shows how to convert reference images to fitted meshes, bind them to a rig
and update just the strips spanning moving joints. It uses a separate
`.fcast` file for surfaces and textures. A `.human` file holds only a
procedural design.

## Profile fields

Use `human_set(p,field,value)` and `human_get(p,field)`. Setters return 1
on success and 0 for an invalid field or value. A failed edit leaves that
field unchanged. `human_min(field)` and `human_max(field)` give inclusive
limits. An invalid getter or range query returns -1. Collect multiple edits,
then call `human_sync(p)` once before rendering. Advancing or sampling a
motion also synchronizes edits. The fields below have the `HUMAN_` prefix.

| Fields | Values |
| --- | --- |
| `HEIGHT` | 1450–2100 mm, sole to crown in the straight pose, excluding hair |
| `SHOULDERS`, `HIPS` | 300–520 and 270–480 mm respectively, design widths before adding volume and clothing |
| `LEGS` | 475–575 thousandths of height, sole to hip joint |
| `ARMS` | 850–1150 thousandths of the reference arm length for that height |
| `MUSCLE`, `FAT`, `CHEST` | 0–1000 artistic shape controls. `FAT` is labelled Softness in the studio |
| `FACE_WIDTH`, `JAW`, `CHEEKS`, `AGE` | 0–1000 for face width, jaw width, cheek fullness and age lines |
| `EYES`, `EYE_OPENING`, `BROW_ANGLE` | 0–1000 for eye spacing, lid opening and brow tilt |
| `NOSE`, `NOSE_WIDTH`, `MOUTH_WIDTH`, `SMILE` | 0–1000 for nose depth, nose width, mouth width and expression |
| `SKIN`, `IRIS`, `HAIR_COLOUR` | RGB integers, e.g. `0x542522` |
| `HAIR` | `HAIR_SHORT`, `HAIR_WAVES`, `HAIR_BUN`, `HAIR_BOB`, `HAIR_CURLS`, `HAIR_NONE`, `HAIR_TOUSLED`, `HAIR_KNOT` |
| `BEARD` | 0 for none, 1 for moustache, 2 for beard, 3 for `STUBBLE` |
| `TOP` | `TEE`, `JACKET`, `HOODIE`, `FLIGHT`, `FIELD_SHIRT`, `UNIFORM`, `OVERSHIRT` |
| `BOTTOM` | `JEANS`, `JOGGERS`, `CARGO`, `WORKWEAR`, `LINEN` |
| `SHOES` | `SNEAKERS`, `BOOTS`, `HIGH_TOPS` |
| `HAT`, `BAG`, `VEST` | 0 for none. Use `CAP` for the hat, `SLING` or `TOTE` for the bag, `UTILITY_VEST` for the vest |
| `BELT`, `PRINT` | 0 for none. Use `LEATHER_BELT` or `DUTY_BELT` for the belt, `SUNSET` or `WAVES` for the back print |
| `GLASSES`, `GLOVES`, `WATCH`, `JEWELLERY` | 0 or 1. Jewellery adds hoops and a pendant with the open overshirt |
| `TOP_COLOUR`, `BOTTOM_COLOUR`, `SHOE_COLOUR`, `ACCENT`, `BASE_COLOUR`, `GEAR_COLOUR`, `HAT_COLOUR` | RGB integers |

There are also setters for common edits, such as `human_height(p,1800)`,
`human_hair(p,HUMAN_HAIR_BOB)` and `human_wear(p,HUMAN_BOOTS)`.
`human_clear_accessories(p)` removes headwear, bags, belts, prints,
vest, watch, gloves and jewellery and resets their palette. It preserves
the person, glasses and the three main garments.

For saves or replication allocate `human_profile_bytes()` bytes.
`human_pack(p,buffer,capacity)` returns the bytes written or zero.
`human_unpack(p,buffer,size)` validates the exact length, version and all
fields before applying any changes. Pass a real buffer of the stated size.
Version 3 is 352 bytes. The first eight bytes are `48 55 4d 41 4e 00 03 00`,
followed by 43 little-endian 64-bit words in [field order](profile.flex).
The reader accepts version 2 (312 bytes) and version 1 (216 bytes).
Both start with the five new facial controls at 500. Version 1 also
receives defaults for the added equipment, age and colour fields.
The measurements carry over, but the updated meshes can change the silhouette.
A profile saves appearance only. Store gameplay state and motion separately.

## Motion and attachments

`human_place(p,x,y,z,yaw)` sets the foot position in millimetres and
heading in millidegrees. Y is up. At zero yaw the person faces −Z,
at 90000 they face +X. `human_look(p,yaw,pitch)` adds a head turn of
up to ±75000 and pitch of ±45000. Positive pitch looks up. Synchronize
after changing the gaze.

`human_action(p)` returns the selected clip, or -1 for a null person.
`human_play(p,action)` starts an in-place clip. `human_fade(p,action,ms)`
blends from the current animated pose. `human_sample(p,ms)` evaluates
absolute clip time. `human_step(p,dt_ms)` advances by a delta up to 60000 ms.
Use elapsed time since the action started, including during a fade.
`human_period(action)` returns the cycle duration in milliseconds.

| Clip | ID | Period |
| --- | --- | --- |
| `HUMAN_STAND` | 0 | static |
| `HUMAN_IDLE` | 1 | 3600 ms |
| `HUMAN_WALK` | 2 | 1120 ms |
| `HUMAN_JOG` | 3 | 720 ms, loose fists |
| `HUMAN_WAVE` | 4 | 1600 ms, open left palm |

`human_arm_swing(p,right,left)` sets how far each arm swings when walking
or jogging. Use 1000 for full movement and 0 for the resting shoulder
and elbow angles. For a bag held against the right side, try
`human_arm_swing(p,220,1000)` before `human_sync`. These settings belong
to the playback state and survive a scene change.

The game owns movement. To match a walk to distance travelled, use
`human_sample(p,distance_mm*human_period(HUMAN_WALK)/human_stride_mm(p,HUMAN_WALK))`.
Ensure the actor is in the walk clip first. The stride scales with leg length.
`human_controller(p)` returns a borrowed [game character](../../docs/game.md)
whose half-width and height follow the profile. It preserves position and
velocity on refits. Check available clearance before growing the character
in a confined space.

```flex
let controller=human_controller(p);
game_walk(controller,solids,dx,dz,jump,gravity);
human_drive(p,controller,yaw);
human_step(p,dt_ms);
```

`human_bone(p,joint)` returns a stable engine group while attached.
Available joint constants are `HUMAN_ROOT`, `HUMAN_PELVIS`,
`HUMAN_CHEST_JOINT`, `HUMAN_HEAD`, `HUMAN_EYE_MOUNT` and the
`HUMAN_LEFT_` and `HUMAN_RIGHT_` versions of `SHOULDER`, `ELBOW`,
`HAND`, `HIP`, `KNEE` and `FOOT`. Hand groups pivot at the wrist.
`human_eye_height(p)` gives standing eye height in millimetres. Use the
eye mount for the actual animated camera position.

```flex
let hand=human_bone(p,HUMAN_RIGHT_HAND);
let tool=engine_add(e,hand,engine_box(e,32,28,150),engine_material(e,0x596068));
engine_position(e,tool,0,-94,32);
let fps=engine_fps_create(e);
engine_fps_attach(fps,human_bone(p,HUMAN_EYE_MOUNT),0);
```

## Falling and standing up

Add `import "human/ragdoll.flex";` for [game physics](../../docs/game.md#humanoid-ragdolls).
Launch an attached, unparented, unit-scale character from its evaluated
pose. The game owns a separate ragdoll slot and fixed-step clock.

```flex
let world=game_ragdolls(1,solids);
let r=game_ragdoll(world,0);
human_ragdoll_launch(p,r,5,55,14);
```

Velocities are millimetres per 60 Hz tick. While falling, call
`human_ragdoll_step(p,world,0,recover,0)` once per tick and
`human_ragdoll_sample(p,r,fraction)` before rendering. Fraction 0 shows
the previous tick and 1000 the current tick. For cosmetic one-way contact,
use `human_ragdoll_step(p,world,0,0,1)`. For full physics ramp `recover`
from 0 to 1000 over several ticks to return toward the standing pose, then
call `human_play` or `human_sample` to resume normal animation.
Keep the same proportions and heading during a fall. The solver uses
fitted link lengths, conservative collision pads and a gameplay estimate
of mass in kilograms from `human_mass_kg`. The renderer caps joint bends
at 120 degrees. These values are for game animation.

## Rendering limits and checks

The figures are stylized clothed adults built from fitted sections.
The clothing follows the body without cloth simulation. Extreme combinations
of measurements, hand poses or falls can intersect. There is no imported
skeleton retargeting or facial speech animation.

Unchanged actors retain their geometry. Identical immutable pieces share
meshes. An independent edit gives the affected fitted pieces private
fixed-topology buffers that can be reused. A colour change only changes
instance tints. Editing the eyelid opening, brow angle or mouth width
leaves the skull mesh in place. A walking frame updates at most four bend
strips and the trouser yoke, in addition to the joint transforms. Mesh storage belongs to
the engine and lasts until the scene closes. Reuse actors with `human_copy`
or `human_seed` instead of repeatedly detaching and rebuilding them.
Use [renderer statistics](../engine/README.md) to size your scene.

```sh
flexscript scripts/test-render.flex -o build/render/check
build/render/check --compiler "$(command -v flexscript)" --web
node tests/render/browser.mjs build/render/atelier.wasm /usr/lib/chromium/chromium --hardware --photo
```

The first test driver runs the [native checks](../../tests/render/human.flex)
and the [Wasm checks](../../tests/render/atelier.mjs), including a
byte-for-byte native profile comparison. The optional Chromium run exercises
the actual page. Add `--webgl` or `--software` for the fallback paths.
