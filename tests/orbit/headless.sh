#!/bin/bash
# Build in an empty directory and run from outside the checkout. The renderer
# and game must run without a display server or any other installed targets.
set -euo pipefail
cd "$(dirname "$0")/../.."
export FLEXSCRIPT=${FLEXSCRIPT:-build/orbit/flexscript}
unset DISPLAY WAYLAND_DISPLAY
export SDL_VIDEO_DRIVER=invalid SDL_VIDEODRIVER=invalid
d=$(mktemp -d "$PWD/build/orbit/headless.XXXXXXXX")
trap 'rm -rf -- "$d"' EXIT
function programs {
    find "$1" -type f ! -name '*.hsaco' -printf '%f\n' | LC_ALL=C sort
}
examples/orbit/build.sh "$d" minimal
[[ $(programs "$d") == minimal ]]
(cd / && "$d/minimal")
for file in preview.png beauty.png beauty.exr; do [[ -s "$d/$file" ]]; done
examples/orbit/build.sh "$d/comp" grade
[[ $(find "$d/comp" -type f -printf '%f') == grade ]]
"$d/comp/grade" --input "$d/beauty.exr" --object 42 --pass matte --capture "$d/bronze.png"
examples/orbit/build.sh "$d/layers" layers
examples/orbit/build.sh "$d/packing" pack-impact
[[ $(find "$d/packing" -type f -printf '%f') == pack-impact ]]
examples/orbit/build.sh "$d/playback" breach
[[ $(programs "$d/layers") == layers && $(programs "$d/playback") == breach ]]
[[ ! -e "$d/playback/gas-transfer.hsaco" ]]
(cd / && "$d/layers/layers" --output "$d/cache" --time 5600 --frames 1 --grid 24 --quality 1 --sky-size 64 &&
    "$d/packing/pack-impact" --input "$d/cache" --output "$d/packed" --grid 24 &&
    "$d/playback/breach" --input "$d/packed" --grid 24 --width 320 --height 180 --samples 3 --capture "$d/impact.png")
[[ -s "$d/impact.png" ]]
examples/orbit/build.sh "$d/flight" game orbit export
[[ $(programs "$d/flight") == $'export\ngame\norbit' ]]
for target in unknown editor tide-project; do
    if examples/orbit/build.sh "$d/bad" "$target" 2>/dev/null; then exit 1; fi
    [[ ! -e "$d/bad" ]]
done
# Reject old scene commands before initializing the GPU or writing a fallback.
for program in orbit export; do
    if "$d/flight/$program" --scene missing --kernels "$d/missing/" --capture "$d/bad.png" --glb "$d/bad.glb" 2>"$d/error"; then
        exit 1
    fi
    grep -q -- '--scene is no longer supported' "$d/error"
    [[ ! -e "$d/bad.png" && ! -e "$d/bad.glb" ]]
done
cd /
settings=(--kernels "$d/flight/" --width 520 --height 260 --quality 0 --raw)
"$d/flight/game" --replay --record "$d/take.fxrp" --ticks 5 --clean "${settings[@]}" >"$d/game.rgba"
bytes=$(stat --format=%s "$d/game.rgba")
frame_size=$((520*260*4))
(( bytes>0 && bytes%frame_size==0 ))
"$d/flight/orbit" --flight "$d/take.fxrp" --start 1 --fps 24 --frames "$((bytes/frame_size))" \
    --raster "${settings[@]}" | cmp "$d/game.rgba" -
echo 'Standalone builds and frame-exact 120 Hz game to 24 fps replay passed.'
