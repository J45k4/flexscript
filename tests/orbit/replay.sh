#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export FLEXSCRIPT=${FLEXSCRIPT:-build/orbit/flexscript}
export WIDTH=520 HEIGHT=260 SAMPLES=2 DEPTH=1 QUALITY=0
d=$(mktemp -d build/orbit/flight-check.XXXXXXXX)
trap 'rm -rf -- "$d"' EXIT
# Cut just after the first gate, so both a rig change and a partial take
# are present. 150 ticks and 18 held frames should last exactly 2 seconds.
build/orbit/game --width "$WIDTH" --height "$HEIGHT" --replay --record "$d/input.fxrp" --frames 30 --clean --ticks 5
examples/orbit/replay.sh "$d/report" "$d/input.fxrp"
cmp "$d/input.fxrp" "$d/report/Peregrine.fxrp"
printf '1 26 chase\n27 4 orbit\n' | cmp - "$d/report/edit"
for movie in Game Film Flight; do
    rate=$(ffprobe -v error -show_entries stream=duration -of csv=p=0 "$d/report/$movie.mp4")
    [[ $rate == $'2.000000\n2.000000' ]]
    tags=$(ffprobe -v error -select_streams v:0 -of csv=p=0 \
        -show_entries stream=color_range,color_space,color_transfer,color_primaries "$d/report/$movie.mp4")
    [[ $tags == tv,bt709,bt709,bt709 ]] || { echo "Unexpected color tags in $movie ($tags)" >&2; exit 1; }
done
cp "$d/report/Flight.mp4" "$d/first.mp4"
examples/orbit/replay.sh "$d/report" "$d/input.fxrp"
cmp "$d/first.mp4" "$d/report/Flight.mp4"
if WIDTH=524 examples/orbit/replay.sh "$d/report" "$d/input.fxrp" 2>/dev/null; then exit 1; fi
cmp "$d/first.mp4" "$d/report/Flight.mp4"
build/orbit/layers --output "$d/impact" --grid 24 --quality 1 --time 5600 --frames 2 --sky-size 64
export IMPACT="$d/impact" IMPACT_GRID=24
examples/orbit/replay.sh "$d/alternate" "$d/input.fxrp"
cmp "$d/report/Pursuit.wav" "$d/alternate/Pursuit.wav"
! cmp -s "$d/report/Game.mp4" "$d/alternate/Game.mp4" || exit 1
cp "$d/alternate/Flight.mp4" "$d/before.mp4"
mv -T "$d/impact" "$d/moved"
export IMPACT="$d/moved"
examples/orbit/replay.sh "$d/alternate" "$d/input.fxrp"
cmp "$d/before.mp4" "$d/alternate/Flight.mp4"
printf 'changed' >> "$IMPACT/Gas/Plume_0000.vdb"
if examples/orbit/replay.sh "$d/alternate" "$d/input.fxrp" 2>/dev/null; then exit 1; fi
cmp "$d/before.mp4" "$d/alternate/Flight.mp4"
echo 'Shared replay, synchronized sound, cached shots and playback durations passed.'
