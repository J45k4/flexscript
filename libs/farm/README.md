# Flexscript render and simulation farm

The [native CLI](../../examples/farm/main.flex) runs one worker per process on
Linux x86-64 with `close_range` support (kernel 5.9 or newer). Start
any number of workers on the same host or on machines
sharing **one trusted job directory**. Each worker claims one task at a time.
The plan and all progress live on disk. No coordinator process, listener,
shell command in a plan, graphics API, or language extension is required.

## Run a shot

From the repository root, build the CLI and create a fresh job. This example
assumes a local Orbit renderer has already been built on each render host.

```sh
mkdir -p build/farm-test
build/flexscript-rt examples/farm/main.flex -o build/farm-test/farm
farm=build/farm-test/farm
job=build/farm-test/shot-01
"$farm" plan "$job" --frames 48 --fps 24 --start-ms 1500 \
    --width 1280 --height 720 --samples 4 --timeout-ms 300000 --attempts 3

"$farm" worker "$job" --renderer build/orbit/orbit & first=$!
"$farm" worker "$job" --renderer build/orbit/orbit & second=$!
wait "$first"
wait "$second"
"$farm" verify "$job"
```

For several hosts, create the plan once on the share. Run a worker on each
host using its own mount path and local executable. Run from the directory
where the renderer expects its assets. Use matching binaries and assets.
The renderer inherits the local environment and standard streams. The
worker calls the executable directly. The generic version 1 protocol uses
the following fixed argument list.

```text
--time INTEGER_MS --width W --height H --samples N --capture ABSOLUTE_PATH.png
```

The renderer must finish writing and close the PNG before exiting with
status zero. Time for frame `i` is `start_ms + floor(i * 1000 / fps)`.
The example produces `frames/000000.png` through `frames/000047.png`
and an ordered `frames.csv` with frame number, time, relative path, byte
count and decimal CRC32. Use the sequence pattern `frames/%06d.png` and
the planned frame rate in an editor or encoder. The farm produces the
sequence, with no soundtrack or container encoding.

## Render Orbit from simulation checkpoints

The Orbit-specific options below select a version 3 numeric plan. For
example, render two seconds starting just before the rupture and preserve
the scene-linear channels for grading.

```sh
examples/orbit/build.sh
farm=build/orbit/farm
job=build/orbit/breach-01
"$farm" plan "$job" --frames 48 --fps 24 --start-ms 5300 \
    --width 1280 --height 536 --samples 8 --depth 3 --denoise 2 \
    --bakes 4 --quality 2 --grid 64 --shutter 165 --passes 2
"$farm" worker "$job" --renderer build/orbit/orbit
"$farm" verify "$job"
build/orbit/grade --input "$job/frames/000024.exr" --capture build/orbit/breach.png
```

Run the same worker command on additional hosts to share the job. A
worker with `--bake-only` stops before drawing frames. It needs the same
renderer and GPU as the render workers. The optional bake stage creates
`cache/000000.sim` and subsequent checkpoints, each from an independent
start at the scene origin. Checkpoint `k` belongs to the group beginning
at frame `floor(k * frames / bakes)`. Each frame restores the latest
checkpoint at or before its first shutter sample, including the fracture,
gas and exchange state. All bakes must complete before rendering begins.
Benchmark the number of bakes for the shot. Each one incurs simulation,
compression, storage and transfer costs.

Version 3 workers pass the original start time, frame number and fps
separately. Orbit evaluates the same rounded microsecond time as an
uninterrupted local sequence. The index column is `time_us`. Older version
1 and 2 jobs keep their original millisecond timing and `time_ms` index.
Use a new job when changing the version or renderer.

| Orbit option | Default | Range or meaning |
| --- | --- | --- |
| `--bakes` | 0 | 0 to frame count, 0 replays from the start for every frame |
| `--grid` | 64 | 16–192 cells along each gas axis |
| `--quality` | 1 | 0–2 for scene geometry |
| `--shutter` | 0 | 0–360 degrees |
| `--depth` | 2 | 0–32 secondary bounces |
| `--denoise` | 1 | 0–5 split-light filter passes |
| `--passes` | 0 | 0 for PNG, 1 for linear Rec.709 EXR, 2 for ACEScg EXR |

Orbit accepts up to 8,192 per dimension, 16,777,216 pixels and 4,096
samples. EXR plans produce `frames/%06d.exr` with 25 channels including
lighting, motion and two Cryptomatte ranks. Workers check dimensions,
primaries, expected channel names and types, decode every chunk and
record the file CRC. EXR files can be up to 2 GiB. Physics caches require
libzstd and matching grid sizes. Checkpoints and images have separate
validation and recovery records.

## Simulate and reduce

```sh
job=build/farm-test/impacts-01
"$farm" plan "$job" --runs 200 --shards 16 --steps 96 --seed 35
"$farm" worker "$job" & first=$!
"$farm" worker "$job" & second=$!
wait "$first"
wait "$second"
"$farm" verify "$job"
```

Each independent run uses the [breakable lattice solver](../physics/structure.md).
A sixth node strikes a five-node beam off centre. The seed and run index
select speed, impact offsets, yield and failure strain. Fixed integer ticks
advance contact and link damage. The solver checks total x momentum before
accepting each row. Output includes contacts, broken links, first break
tick (zero if intact), tip displacement and velocity in solver units.

Shard `i` covers the half-open interval from `floor(i * runs / shards)`
to `floor((i + 1) * runs / shards)`. Each writes a headerless CSV under
`shards/`. Once every shard succeeds, one worker copies the shards in
index order, checks their sizes and CRCs, and adds a single header in
`simulation.csv`. Changing shard boundaries, worker count or completion
order preserves the merged bytes for a fixed solver, seed and tick count.

Use [simulation.flex](simulation.flex) directly for a replay. Reuse one
world and one row buffer for successive runs. The 12 words follow the order
in `farm_impact_header()`.

```flex
import "libs/farm/simulation.flex";

fn main() {
    let world=farm_impact_world();
    let row=alloc(96);
    if !farm_impact(world,35,2,96,row) {return 1;}
    return load64(row+56)!=1;
}
```

A plan can include both `--runs` and `--frames`. The stage order is
simulation shards, simulation merge, optional Orbit physics bakes, movie
frames, frame index. Empty stages are skipped. The merge is a prerequisite
for the first frame. The parameter sweep produces a separate CSV. Orbit
consumes the physical state from the bake stage. A CPU host can run
`farm worker DIR --simulation-only` to stop after the merge. A regular
worker on a job with frames needs `--renderer LOCAL_EXECUTABLE`.

## Options and progress

All plan values are decimal integers. Include at least one frame or run.
The job directory must be new and its parent must exist.

| Plan option | Default | Range |
| --- | --- | --- |
| `--frames`, `--runs` | 0 each | 0–1,000,000 each |
| `--width`, `--height` | 1920, 1080 | 1–16,384 each, at most 64 million pixels |
| `--fps`, `--start-ms` | 24, 0 | 1–1,000 fps, 0–1,000,000,000 ms |
| `--samples` | 1 | 1–65,536 |
| `--shards` | smaller of 16 and runs | 1–runs, or 0 without simulation |
| `--steps`, `--seed` | 96, 1 | 1–10,000 ticks, 0–2,147,483,647 |
| `--attempts` | 3 | 1–32 per task, including the first attempt |
| `--timeout-ms` | 300,000 | 10–86,400,000 per child, including reductions |

- `farm status DIR` reports counts by stage and the effective attempt
  budget. `--verbose` adds attempt history, worker IDs and active ages.
  It is a read-only scan. Concurrent changes may appear on the next scan.
- `farm worker DIR` resumes existing work. `--limit N` stops after at most
  N locally claimed attempts, including retries, merges and indexes.
  Without a limit workers wait for active peers and recover expired claims.
- `farm verify DIR` rereads completed outputs, checking sizes and CRC32.
  PNG validation covers the signature, header, dimensions, data presence,
  chunk lengths and CRCs, and final IEND. It does not inflate pixel data.
  Non-EXR outputs are limited to 512 MiB each. Keep the whole job intact. Public
  outputs and their winning work files are hard links to the same bytes.
- After exhausting attempts, fix the local cause, run `farm retry DIR`
  once and restart workers. This grants one extra attempt per task up to
  32, keeping all successes. Workers read the budget when starting.
  Use a fresh job for changed settings, renderer versions or damaged data.

Exit 0 indicates success for the requested command, including a deliberate
worker limit. Exit 1 indicates an input, storage, or verification error.
Exit 2 indicates exhausted attempts. Status and verification return 3 for
an incomplete job. A failed stage blocks all later stages.

## Storage protocol and trust

Use an access-controlled filesystem with one effective UID across workers,
atomic no-replace hard links, regular file and directory fsync, and coherent
visibility of newly closed files. Directories are created with mode 0700.
For NFS, verify these operations and close-to-open behavior on your mount,
keep clocks synchronized and choose timeouts well above cache delays.
The local tests do not establish correctness for a particular NFS server.
A disconnected hard mount can block filesystem calls beyond a child timeout.

The numeric versioned `plan` is published last during creation. Each attempt
has a unique stem under `state/`. A worker writes and syncs a private file
containing its random ID and wall-clock start time, then hard-links it to
the immutable `.claim` name. Only the winner runs the child. A local
monotonic timer bounds the child. The worker kills the child process group
on timeout and asks Linux to kill the direct child if the worker dies.

Each attempt writes its own file under `work/`. Success requires a valid,
synced file and directory. Success, child failure and expiry all compete
to hard-link a record into the same immutable `.result` slot. A peer can
expire a claim after the configured timeout plus 1 second and 10% grace.
An expired worker may finish computing but cannot replace the winning
outcome or publish over a retry. Only a committed success is linked to
its public name. If interrupted between those operations, another worker
restores the missing link on resume. Crashes can leave unused temporary
files or losing attempts. Archive or remove the whole job only after
workers have stopped and the required outputs have been copied out.

The directory, all participants, local executables and their assets must
be trusted. Keep jobs private, never edit active records or outputs, and
avoid side effects outside the capture path. Execution can happen more than
once after expiry. CRCs detect accidental damage and provide no authentication.
The CLI accepts no executable names, code, templates, paths or additional
renderer arguments from a plan.

## Test

```sh
tests/farm/run.sh
```

The test builds native Flexscript programs in a fresh directory inside
`build/farm-test` using `build/flexscript-rt` or `FLEX_COMPILER`.
An independent [two-pixel PNG renderer](../../tests/farm/fixtures/renderer.flex)
gates two simultaneous workers using different paths to one directory.
The suite compares serial and distributed
physics, checks frame timing and dependency barriers, exercises a CPU-only
worker, kills and pauses workers, and checks retry exhaustion, timeouts,
malformed captures, missing or conflicting public links, malformed results
and a late owner's failed commit.
It needs neither Orbit nor a graphics device.
