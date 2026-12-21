#!/bin/bash
# Called from the project root after building Orbit. Every program is a
# separate process and allocates its own HSA context and FEM arena.
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d build/orbit/test-restart.XXXXXXXX)
trap 'rm -rf -- "$d"' EXIT
app=build/orbit/orbit
farm=build/orbit/farm
args=(--grid 32 --width 323 --height 135 --samples 3 --shutter 165 --depth 2)
"$app" "${args[@]}" --time 6052 --bake "$d/early.sim"
"$app" "${args[@]}" --time 6400 --bake "$d/late.sim"
"$app" "${args[@]}" --time 6400 --resume "$d/early.sim" --bake "$d/resumed.sim"
cmp "$d/late.sim" "$d/resumed.sim"
"$app" "${args[@]}" --time 6400 --resume "$d/early.sim" --raw16 > "$d/restart.rgba"
"$app" "${args[@]}" --time 6400 --raw16 > "$d/direct.rgba"
cmp "$d/direct.rgba" "$d/restart.rgba"
[[ $(stat --format=%s "$d/direct.rgba") == $((323*135*8)) ]]
function refuse_cache {
    local rc=0
    "$app" --grid "$1" --time "$2" --resume "$3" --bake "$d/invalid.sim" 2>"$d/error.log" || rc=$?
    [[ $rc == 1 && ! -e "$d/invalid.sim" ]]
    grep -q 'invalid, incompatible or future physics checkpoint' "$d/error.log"
}
head -c 1024 "$d/early.sim" > "$d/truncated.sim"
cp "$d/late.sim" "$d/corrupt.sim"
printf 'deadbeef' | dd of="$d/corrupt.sim" bs=1 seek=24 conv=notrunc status=none
refuse_cache 32 6400 "$d/truncated.sim"
refuse_cache 32 6400 "$d/corrupt.sim"
refuse_cache 40 6400 "$d/early.sim"
refuse_cache 32 6052 "$d/late.sim"
job="$d/two workers"
"$farm" plan "$job" --frames 5 --start-ms 6120 --bakes 2 "${args[@]}"
function two_workers {
    "$farm" worker "$job" --renderer "$app" "$@" & local pid=$!
    "$farm" worker "$job" --renderer "$app" "$@"
    wait "$pid"
}
two_workers --bake-only
[[ -s "$job/cache/000001.sim" && ! -e "$job/frames/000000.png" ]]
two_workers
"$farm" verify "$job"
[[ $(wc -l < "$job/frames.csv") == 6 ]]
grep -q '^4,6286667,frames/000004.png,' "$job/frames.csv"
"$app" "${args[@]}" --time 6120 --start 4 --capture "$d/direct.png"
cmp "$d/direct.png" "$job/frames/000004.png"
for space in 1 2; do
    flags=()
    if [[ $space == 2 ]]; then flags+=(--acescg); fi
    job="$d/linear-$space"
    "$farm" plan "$job" --frames 2 --start-ms 1600 --fps 30 --bakes 1 --passes "$space" "${args[@]}"
    two_workers
    "$farm" verify "$job"
    grep -q '^1,1633333,frames/000001.exr,' "$job/frames.csv"
    "$app" "${args[@]}" --time 1600 --start 1 --fps 30 --exr-only --compress-exr "${flags[@]}" --exr "$d/direct.exr"
    cmp "$d/direct.exr" "$job/frames/000001.exr"
    # A size-preserving corruption of a committed frame must fail verify.
    printf 'bad!' | dd of="$job/frames/000001.exr" bs=1 conv=notrunc status=none
    if "$farm" verify "$job" 2>"$d/error.log"; then exit 1; fi
    grep -q 'output failed verification' "$d/error.log"
done
echo 'Restarted physics, motion-blurred RGBA16, PNG and both EXR spaces match direct renders.'
