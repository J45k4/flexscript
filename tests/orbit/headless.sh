#!/bin/bash
# Build in an empty directory and run from outside the checkout. The renderer
# and game must run without a display server or any other installed targets.
set -euo pipefail
cd "$(dirname "$0")/../.."
export FLEXSCRIPT=${FLEXSCRIPT:-build/orbit/flexscript}
unset DISPLAY WAYLAND_DISPLAY
export SDL_VIDEO_DRIVER=invalid SDL_VIDEODRIVER=invalid
mkdir -p build/orbit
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
"$FLEXSCRIPT" scripts/flexvideo.flex -o "$d/flexvideo"
"$FLEXSCRIPT" scripts/bench-video-game.flex -o "$d/bench-game"
"$FLEXSCRIPT" examples/orbit/flight-score.flex -o "$d/flight-score"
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
settings=(--kernels "$d/flight/" --width 520 --height 260 --quality 0)
"$d/flight/game" --replay --record "$d/take.fxrp" --ticks 5 --clean --raw "${settings[@]}" >"$d/game.rgba"
bytes=$(stat --format=%s "$d/game.rgba")
frame_size=$((520*260*4))
(( bytes>0 && bytes%frame_size==0 ))
"$d/flight/orbit" --flight "$d/take.fxrp" --start 1 --fps 24 --frames "$((bytes/frame_size))" \
    --raster --raw "${settings[@]}" | cmp "$d/game.rgba" -
echo 'Standalone builds and frame-exact 120 Hz game to 24 fps replay passed.'

# Compare GPU capture and the independent RGBA pipe, including their MP4
# tables. The game records until stopped, Orbit knows its count in advance.
encode=(encode --width 520 --height 260 --threads 1 --qp 19 --keyint 5)
"$d/flight/game" --playback "$d/take.fxrp" --ticks 5 --frames 12 --clean --keyint 5 \
    --capture "$d/game.mp4" "${settings[@]}"
head -c "$((12*frame_size))" "$d/game.rgba" | "$d/flexvideo" "${encode[@]}" \
    --fps 120 --scale 5 --output "$d/open.mp4"
cmp "$d/game.mp4" "$d/open.mp4"
"$d/flight/orbit" --flight "$d/take.fxrp" --start 1 --fps 24 --frames 12 --raster --keyint 5 \
    --capture "$d/orbit.mp4" "${settings[@]}"
"$d/flexvideo" "${encode[@]}" --fps 24 --frames 12 --output "$d/fixed.mp4" <"$d/game.rgba"
cmp "$d/orbit.mp4" "$d/fixed.mp4"
echo 'Open-ended game and fast-start Orbit MP4 match serial CPU encoding.'

# The clean renderer exposes a reusable VRAM surface. An async capture
# and a CLI re-encode of the same pixels must produce the identical
# fragmented recording, including the final audio-only fragment.
"$d/flight-score" --flight "$d/take.fxrp" --output "$d/flight.wav" > "$d/cuts"
bench=("$d/bench-game" "${settings[@]}" --rdna-encode --async 4 --frames 12 --keyint 5 --unpaced --audio "$d/flight.wav")
"${bench[@]}" --capture "$d/direct.mp4" > "$d/direct.log"
"${bench[@]}" --copy --capture "$d/copied.mp4" > "$d/copied.log"
grep -Eq 'direct frames=[1-9][0-9]* ' "$d/direct.log"
grep -Fq 'direct frames=0  copied frames=12' "$d/copied.log"
cmp "$d/direct.mp4" "$d/copied.mp4"
"$d/flight/game" --playback "$d/take.fxrp" --ticks 5 --frames 12 --clean --keyint 5 \
    --rdna-encode --async 3 --bitrate 2000000 --fragment 3 --capture "$d/device.mp4" \
    --audio "$d/flight.wav" --instant-replay "$d/tail.mp4" --replay-frames 8 "${settings[@]}"
head -c "$((12*frame_size))" "$d/game.rgba" | "$d/flexvideo" "${encode[@]}" \
    --fps 120 --scale 5 --rdna "$d/flight" --bitrate 2000000 --fragment 3 \
    --audio "$d/flight.wav" --output "$d/stream.mp4"
cmp "$d/device.mp4" "$d/stream.mp4"
# A separate presentation can read the same slot before submission
# without changing either the movie or the preview.
"$d/flight/game" --playback "$d/take.fxrp" --ticks 5 --frames 12 --clean --raw --keyint 5 \
    --rdna-encode --async 3 --bitrate 2000000 --fragment 3 --capture "$d/preview.mp4" \
    --audio "$d/flight.wav" "${settings[@]}" > "$d/preview.rgba"
head -c "$((12*frame_size))" "$d/game.rgba" | cmp - "$d/preview.rgba"
cmp "$d/device.mp4" "$d/preview.mp4"
# Both the raster draw and the film shutter can render straight into a
# recorder slot. A one-slot queue exercises reuse after every handoff.
for mode in raster film; do
    flags=(--samples 2 --shutter 180 --depth 1)
    if [[ $mode == raster ]]; then flags=(--raster); fi
    for slots in 0 1 4; do
        "$d/flight/orbit" --flight "$d/take.fxrp" --start 1 --fps 24 --frames 5 --keyint 3 \
            --rdna-encode --async "$slots" --capture "$d/$mode-$slots.mp4" "${flags[@]}" "${settings[@]}"
    done
    cmp "$d/$mode-0.mp4" "$d/$mode-1.mp4"
    cmp "$d/$mode-0.mp4" "$d/$mode-4.mp4"
done
for cmd in yuv pcm; do
    "$d/flexvideo" live "$cmd" < "$d/device.mp4" > "$d/all.$cmd"
    "$d/flexvideo" "$cmd" "$d/device.mp4" | cmp - "$d/all.$cmd"
    "$d/flexvideo" "$cmd" "$d/tail.mp4" > "$d/tail.$cmd"
    tail -c "$(stat -c %s "$d/tail.$cmd")" "$d/all.$cmd" | cmp - "$d/tail.$cmd"
done
test "$(stat -c %s "$d/tail.pcm")" -eq $((7*2000*4))
test "$(stat -c %s "$d/tail.yuv")" -eq $((7*520*260*3/2))
# No primary destination. An incomplete B group must drain to the replay.
"$d/flight/orbit" --flight "$d/take.fxrp" --start 1 --fps 24 --frames 12 --raster \
    --keyint 5 --async 2 --codec high --bframes 3 --instant-replay "$d/only.mp4" \
    --replay-frames 8 "${settings[@]}"
"$d/flexvideo" info "$d/only.mp4" > "$d/only.info"
grep -Fxq 'frames=7' "$d/only.info"
grep -Fxq 'avc_profile_idc=100' "$d/only.info"
"$d/flexvideo" yuv "$d/only.mp4" > /dev/null
echo 'Queued GPU recording, audio, live decoding and instant replay passed.'
