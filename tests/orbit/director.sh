#!/bin/bash
# Build the game and director targets first. The native checks do not need
# ffmpeg. When available, ffprobe independently checks both media clocks.
set -euo pipefail
cd "$(dirname "$0")/../.."
b=${1:-build/orbit}
compiler=${FLEXSCRIPT:-$b/flexscript}
d=$(mktemp -d "$b/director.XXXXXXXX")
trap 'rm -rf -- "$d"' EXIT
"$compiler" tests/orbit/director.flex -o "$d/verify"
flags=()
if [[ ${DIRECTOR_CPU_ONLY:-0} != 1 ]]; then flags=(--sdl); fi
"$d/verify" --output "$d/" "${flags[@]}"
app=("$b/director" --kernels "$b/" --flight "$d/auto.fxrp")
"${app[@]}" --list --save-edit "$d/auto.cine" > "$d/auto.txt"
"${app[@]}" --list --edit "$d/auto.cine" > "$d/reloaded.txt"
cmp "$d/auto.txt" "$d/reloaded.txt"
"${app[@]}" --edit "$d/auto.cine" --cut 2 --rig lead --speed 50 --save-edit "$d/recut.cine" --list > "$d/changed"
grep -q '^2  lead .*linear$' "$d/changed"
"${app[@]}" --highlights --list > "$d/best"
[[ $(grep -c 'highlight$' "$d/best") == 2 ]]
"$b/director" --flight "$d/thirty.fxrp" --list > "$d/thirty.txt"
grep -qx 'simulation ticks 3600  runs 4' "$d/thirty.txt"
for take in one long; do
    "$b/director" --flight "$d/$take.fxrp" --list --save-edit "$d/$take.cine" > "$d/$take.txt"
    "$b/director" --flight "$d/$take.fxrp" --list --edit "$d/$take.cine" | cmp - "$d/$take.txt"
done
grep -qx 'simulation ticks 120  runs 1' "$d/one.txt"
grep -qx 'simulation ticks 14400  runs 14' "$d/long.txt"
printf 'preserve' > "$d/keep.mp4"
for option in '--cut 1' '--speed 0' '--rig bad' '--samples 0' '--width 193' '--shutter 361' '--start 99999'; do
    read -r -a invalid <<< "$option"
    if "${app[@]}" "${invalid[@]}" --capture "$d/keep.mp4" 2>/dev/null; then exit 1; fi
done
[[ $(cat "$d/keep.mp4") == preserve ]]
if "${app[@]}" --save-edit "$d/auto.fxrp" 2>/dev/null; then exit 1; fi
if "$b/game" --playback "$d/auto.fxrp" --director "$d/auto.mp4" 2>/dev/null; then exit 1; fi
if "$b/game" --replay --record "$d/new.fxrp" --director "$d/./new.mp4" 2>"$d/error"; then exit 1; fi
grep -q 'separate director filename stem' "$d/error"
invalid_window() {
    local reason=$1
    shift
    if "$b/game" --replay --director-seconds "$@" 2>"$d/error"; then exit 1; fi
    grep -Fq -- "$reason" "$d/error"
}
invalid_window 'needs a value'
invalid_window 'invalid integer' -1
invalid_window 'invalid integer' 2.5
invalid_window 'invalid integer' 18446744073709551616
invalid_window 'must be 0..120' 121
invalid_window 'duplicate director option' 0 --director-seconds 10
invalid_window 'disables --director' 0 --director "$d/keep.mp4"
invalid_window 'disables --director' 0 --director-at 5
[[ $(cat "$d/keep.mp4") == preserve ]]
if [[ ${DIRECTOR_CPU_ONLY:-0} == 1 ]]; then exit 0; fi
"$compiler" tests/orbit/director-movie.flex -o "$d/movie"
export SDL_VIDEO_DRIVER=dummy SDL_VIDEODRIVER=dummy
game=("$b/game" --kernels "$b/" --ticks 4 --width 520 --height 260 --quality 0)
# The game continues for three frames. The queued movie must end at the
# button, independent of the display stride, and exclude the HUD.
"${game[@]}" --window --playback "$d/auto.fxrp" --frames 9 --director "$d/trigger.mp4" --director-at 6 \
    --director-preset draft --director-width 192 --director-height 108 --director-encoder rdna --director-async 2
"${game[@]}" --replay --frames 6 --record "$d/expected.fxrp" --director "$d/on-exit.mp4" \
    --director-preset draft --director-width 192 --director-height 108 --director-silent --director-frames 1
cmp "$d/trigger.fxrp" "$d/expected.fxrp"
cmp "$d/trigger.fxrp" "$d/on-exit.fxrp"
cmp "$d/trigger.cine" "$d/on-exit.cine"
# Disabling F10 leaves the input recorder and F9 replay operational.
"${game[@]}" --window --replay --frames 6 --record "$d/off.fxrp" --director-seconds 0 \
    --instant-replay "$d/f9.mp4" --replay-frames 6 --keyint 2
cmp "$d/off.fxrp" "$d/expected.fxrp"
[[ -s $d/f9.mp4 ]]
# At tick 144 a one-second window starts at tick 24, or frame 2 at
# 10 fps. The entire movie should match that interval of the full flight.
"${game[@]}" --window --playback "$d/auto.fxrp" --frames 38 --director "$d/short.mp4" \
    --director-at 36 --director-seconds 1 --director-preset draft --director-width 192 \
    --director-height 108 --director-fps 10 --director-shutter 0 --director-speed 100 \
    --director-rig chase --director-no-lighting --director-silent --director-async 0
"$b/director" --flight "$d/short.fxrp" --edit "$d/short.cine" --list > "$d/short.txt"
grep -qx 'simulation ticks 120  runs 1' "$d/short.txt"
"${app[@]}" --preset draft --width 192 --height 108 --fps 10 --shutter 0 --speed 100 \
    --rig chase --no-lighting --silent --async 0 --start 2 --frames 10 --capture "$d/interval.mp4"
cmp "$d/short.mp4" "$d/interval.mp4"
"$b/director" --kernels "$b/" --flight "$d/trigger.fxrp" --edit "$d/trigger.cine" \
    --preset draft --width 192 --height 108 --encoder rdna --async 0 --capture "$d/standalone.mp4"
cmp "$d/trigger.mp4" "$d/standalone.mp4"

# At 100% speed with the original lens and lights, an existing flight must
# reproduce the regular Orbit path tracer, including the exact 120th tick.
if [[ -x $b/orbit ]]; then
    same=(--width 192 --height 108 --start 23 --frames 3 --samples 1 --depth 1 --quality 0
          --fps 24 --shutter 0 --denoise 1 --async 0)
    for codec in h264 av1 hevc10; do
        "${app[@]}" "${same[@]}" --rig chase --speed 100 --no-lighting --silent --codec "$codec" --capture "$d/$codec.mp4"
        "$b/orbit" --kernels "$b/" --flight "$d/auto.fxrp" "${same[@]}" --codec "$codec" --capture "$d/reference.mp4"
        cmp "$d/$codec.mp4" "$d/reference.mp4"
    done
    "$d/movie" "$d/" --formats
fi

# Include the two frames before and after the first cut. The 360-degree
# shutter at 16 fps straddles the boundary for the last outgoing frame.
ms=$(awk '$1==1 { split($3,r,/\.\./); print r[2]; exit }' "$d/auto.txt")
start=$(( (ms*16+999)/1000 - 2 ))
clip=("${app[@]}" --edit "$d/auto.cine" --preset draft --width 192 --height 108 --samples 3
      --fps 16 --start "$start" --frames 4 --keyint 1 --silent)
for rig in chase crane; do
    "${clip[@]}" --shutter 360 --rig "$rig" --capture "$d/$rig.mp4"
done
"${clip[@]}" --shutter 360 --capture "$d/cut.mp4"
"${clip[@]}" --shutter 360 --no-lighting --capture "$d/original-light.mp4"
"${clip[@]}" --shutter 0 --capture "$d/sharp.mp4"
"$d/movie" "$d/"
if command -v ffprobe >/dev/null; then
    ffprobe -v error -show_entries stream=codec_name,time_base,duration_ts -of csv=p=0 "$d/trigger.mp4" > "$d/probe"
    grep -qx 'h264,1/24,5' "$d/probe"
    grep -qx 'aac,1/48000,10000' "$d/probe"
fi
