# CPU particle effects

Import [particles.flex](particles.flex). All calls use integer words. The simulator
generates local-space samples for a renderer and makes no GPU calls.

```flex
let a=fx_preset_fire();
let s=fx_sim_new(4096);
fx_asset_set(a,0,0,120);
fx_sim_step(s,a,16);
let i=0;
while i<fx_sim_count(s) {
    let y=fx_sim_get(s,i,1);
    i=i+1;
}
```

## Editing and playback

- `fx_asset_new()` starts with one continuous cone. `fx_preset_fire()` adds delayed
  smoke. `fx_preset_explosion()` combines a radial flash with expanding smoke.
- `fx_asset_count(a)` counts records. `fx_asset_add(a)` returns the new zero-based
  index or −1 at 32 records. `fx_asset_get(a,i,f)` returns zero for invalid
  indices. `fx_asset_set(a,i,f,v)` returns 1 on success or 0 without changing
  the record. Setting base RGB updates a previously flat gradient.
- `fx_sim_new(capacity)` accepts 1–1,000,000 particles. Constructors return zero
  on failure. Reuse handles. Each simulator reserves 24 + 112 × capacity bytes.
- `fx_sim_seek(s,a,ms)` samples an absolute time from 0 to 2147483647 ms.
  `fx_sim_step(s,a,dt_ms)` advances by a nonnegative delta. Both return the
  live count. A zero step refreshes edits. Seek to 0 to restart a burst.
  Playback is deterministic and edits also affect existing births.
- Bursts occur exactly at delay. Regular births occur when integrated emission
  reaches each whole particle, including the duration endpoint. Lifetime
  excludes its endpoint. Earlier records and older births take priority at
  capacity. A sample considers at most 4096 + 8 × capacity candidates including
  killed particles and children, so extreme overdraw can omit later emitters.
- `fx_sim_count(s)` and `fx_sim_get(s,i,f)` expose dense samples. Fields 0–4 are
  X, Y, Z in mm (Y up), size in mm and packed RGB. Fields 5–8 are opacity
  (1000 opaque), rotation in millidegrees, zero-based frame and emitter index.
  Fields 9–11 are ballistic velocity in mm/s before horizontal drag and wobble.
  Fields 12–13 carry sprite and blend hints for the renderer. Invalid reads give 0.

## Emitter fields

| Field | Meaning and accepted values |
|---|---|
| 0 | Particles/s, 0–100000 |
| 1 | Lifetime, 1–600000 ms |
| 2 | Launch speed, 0–1000000 mm/s |
| 3 | Signed Y acceleration, ±1000000 mm/s² |
| 4 | Initial size, 0–1000000 mm |
| 5 | Initial RGB, 0x000000–0xffffff |
| 6, 7 | Delay and duration, 0–86400000 ms each. Zero duration runs continuously |
| 8 | Initial burst count, 0–100000 |
| 9 | 0 radial point, 1 sphere surface, 2 upward cone, 3 box, 4 triangle surface |
| 10 | Sphere radius or box half extent, 0–1000000 mm |
| 11 | Cone horizontal spread per axis, 0–1000 thousandths of vertical speed |
| 12, 13 | Midpoint and end size multipliers, 0–1000000 with 1000 at birth |
| 14, 15, 18 | Start, midpoint and end opacity, 0–1000 |
| 16, 17 | Midpoint and end RGB |
| 19 | Horizontal drag, 0–1000. Divide lateral displacement by 1 + drag × seconds / 1000 |
| 20 | X wobble amplitude limit, 0–1000 mm, 400 ms triangle wave |
| 21, 22 | Initial rotation in millidegrees and spin in millidegrees/s, ±1000000 |
| 23–25 | Origin XYZ in mm, ±1000000 |
| 26 | Kill plane Y in mm, ±1000000. −1000000 disables it |
| 27 | Child index plus one, 0 disables, maximum 32 |
| 28 | Flipbook frames over lifetime, 1–4096 |
| 29 | Sprite hint, 0 billboard, 1 stretched, 2 mesh |
| 30 | Blend hint, 0 alpha, 1 additive, 2 soft alpha, 3 soft additive |
| 31–39 | Three XYZ vertices in local mm, ±1000000. Use one emitter per triangle |
| 40, 41 | Start and end rate multipliers, 0–1000, linear over finite duration only |
| 42 | 1 for child-only template, 0 for timeline playback |

`fx_curve(start,mid,end,t)` and `fx_gradient(start,mid,end,t)` interpolate
linearly between keys at 0, 500 and 1000 and clamp outside. RGB uses separate
channels. The floor test assumes a downward crossing from above. On impact
or expiry a valid child emits its burst at the event position plus its origin.
Child delay and continuous rate are ignored for that event. Children cannot
trigger grandchildren.

## FXPA version 1

`fx_asset_save(a,path)` returns 1 on success and 0 on failure. It directly
creates or truncates the named file. `fx_asset_load(path)` returns a new asset
or zero for I/O errors, unknown magic/version, incorrect length, invalid count
or out-of-range fields. Paths are NUL-terminated. File calls use Linux x86-64
syscalls. The file begins with ASCII FXPA, little-endian uint32 version 1 and
little-endian uint64 count. Each emitter stores 43 signed little-endian
64-bit integers in field order. Total length is 16 + 344 × count bytes.

Run from the repository root in a writable directory with no existing
`particles-test.fxpa` file. A successful test returns zero.

```sh
flexscript libs/fx/particles-test.flex -o /tmp/fx-particles-test
/tmp/fx-particles-test
```
