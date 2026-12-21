#!/bin/bash
# Render both views of the same flight. Usage: replay.sh [output] [take.fxrp]
# All cameras, simulated events, lighting, HUD and sound come from Flexscript.
# FFmpeg stacks the views, holds the finish for 18 frames and encodes playback.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=${1:-build/orbit/flight/reel}
take=${2:-}
width=${WIDTH:-1536}
height=${HEIGHT:-640}
samples=${SAMPLES:-24}
depth=${DEPTH:-3}
quality=${QUALITY:-1}
impact=${IMPACT:-}
grid=${IMPACT_GRID:-96}
hold=18
for n in "$width" "$height" "$samples" "$depth" "$quality"; do
    [[ "$n" =~ ^[0-9]+$ ]] || { echo 'Expected numeric flight settings' >&2; exit 2; }
done
(( width>=520 && width<=4096 && height>=260 && height<=4096 && width%2==0 && height%2==0 &&
   samples>=1 && samples<=4096 && depth<=32 && quality<=2 )) || exit 2
if [[ -n "$impact" ]]; then
    [[ "$grid" =~ ^[0-9]+$ ]] && (( grid>=16 && grid<=192 )) || { echo 'Invalid IMPACT_GRID' >&2; exit 2; }
    impact=$(realpath -e -- "$impact")
elif [[ -v IMPACT_GRID ]]; then
    echo 'IMPACT_GRID needs IMPACT' >&2; exit 2
fi
mkdir -p "$dir"/{negative,logs}
dir=$(realpath "$dir")
exec 9>"$dir/.flight.lock"
flock -n 9 || { echo "A flight already owns $dir" >&2; exit 1; }
work=$(mktemp -d "$dir/take.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
rt="$dir/runtime"
if [[ ! -x "$rt/game" ]]; then
    examples/orbit/build.sh "$work/runtime" game orbit flight-score
    (cd "$work/runtime" && sha256sum game orbit flight-score *.hsaco > hashes)
    mv -T "$work/runtime" "$rt"
fi
(cd "$rt" && sha256sum -c --quiet hashes)
base=(--kernels "$rt/" --width "$width" --height "$height" --quality "$quality")
music=()
if [[ -n "$impact" ]]; then
    base+=(--impact "$impact" --impact-grid "$grid")
    music+=(--impact-cues)
fi
flight="$dir/Peregrine.fxrp"
if [[ -f "$flight" ]]; then
    if [[ -n "$take" ]]; then cmp "$take" "$flight"; fi
else
    if [[ -n "$take" ]]; then
        cp -- "$take" "$work/trial"
    else
        "$rt/game" "${base[@]}" --replay --clean --ticks 120 --record "$work/trial"
    fi
    flight="$work/trial"
fi
"$rt/flight-score" --flight "$flight" --hold "$hold" "${music[@]}" --output "$work/Pursuit.wav" >"$work/edit"
if [[ "$flight" == "$work/trial" ]]; then
    flight="$dir/Peregrine.fxrp"
    mv "$work/trial" "$flight"
fi
digest=$(cat "$rt/hashes" "$flight" "$work/edit" | sha256sum)
settings="$width $height $samples $depth $quality $digest"
if [[ -n "$impact" ]]; then
    # Hash only the three inputs read by the native player. Keep paths
    # relative so an intact cache may be moved between render sessions.
    (cd "$impact" && LC_ALL=C && sha256sum Breach.abc Timeline.tsv Gas/Plume_????.vdb) > "$work/fields"
    settings="$settings $grid $(sha256sum < "$work/fields")"
fi
if [[ -f "$dir/settings" ]]; then
    [[ $(cat "$dir/settings") == "$settings" ]] || { echo 'Use a new directory for changed flight settings' >&2; exit 2; }
else
    printf '%s\n' "$settings" > "$dir/settings"
fi
function flight_negative {
    local file=$1 count=$2 fmt=$3 info
    [[ -s "$file" ]] || return 1
    info=$(ffprobe -v error -select_streams v:0 -count_frames \
        -show_entries stream=codec_name,width,height,pix_fmt,r_frame_rate,nb_read_frames -of csv=p=0 "$file") || return 1
    [[ "$info" == "ffv1,$width,$height,$fmt,24/1,$count" ]]
}
function flight_encode {
    ffmpeg -v error -xerror -nostdin -y -f rawvideo -video_size "${width}x$height" -framerate 24 -pixel_format "$1" -i - \
        -c:v ffv1 -threads 5 -level 3 -slicecrc 1 -pix_fmt "$2" -fps_mode passthrough "$3"
}
frames=0
while read -r start count rig; do
    (( start == frames+1 && count>0 ))
    frames=$((frames+count))
    name="$dir/negative/$start.mkv"
    if ! flight_negative "$name" "$count" gbrp16le; then
        printf 'Film frames %d–%d · %s\n' "$start" "$frames" "$rig"
        "$rt/orbit" "${base[@]}" --flight "$flight" --start "$start" --frames "$count" --fps 24 --rig "$rig" \
            --raw16 --shutter 165 --depth "$depth" --samples "$samples" --variance 2>"$dir/logs/$start.log" |
            flight_encode rgba64le gbrp16le "$work/$start.mkv"
        flight_negative "$work/$start.mkv" "$count" gbrp16le
        mv "$work/$start.mkv" "$name"
    fi
    # Paths in the list are generated locally, relative to the list file.
    printf "file '../negative/%d.mkv'\n" "$start" >>"$work/reel.txt"
done <"$work/edit"
(( frames>0 && $(stat --format=%s "$work/Pursuit.wav") == 44+(frames+hold)*2000*6 ))
game="$dir/negative/game.mkv"
if ! flight_negative "$game" "$frames" bgr0; then
    "$rt/game" "${base[@]}" --playback "$flight" --ticks 5 --raw 2>"$dir/logs/game.log" |
        flight_encode rgba bgr0 "$work/game.mkv"
    flight_negative "$work/game.mkv" "$frames" bgr0
    mv "$work/game.mkv" "$game"
fi
filter="settb=1/24,setpts=N,scale=iw:ih:in_range=pc:out_range=tv:out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int"
# vstack creates new frames and can drop the color tags on the input views.
tags="setparams=color_primaries=bt709:color_trc=bt709"
filter+=",format=yuv420p,$tags,tpad=stop_mode=clone:stop=$hold"
codec=(-map 2:a:0 -fps_mode passthrough -c:v libx264 -crf 15 -preset medium -threads 4 -g 48 -c:a aac -b:a 256k
    -color_range tv -colorspace bt709 -color_trc bt709 -color_primaries bt709 -movflags +faststart)
ffmpeg -v error -xerror -nostdin -y -threads 3 -i "$game" -threads 4 -f concat -safe 0 -i "$work/reel.txt" -i "$work/Pursuit.wav" \
    -filter_complex "[0:v]$filter,split[play][top];[1:v]$filter,split[movie][bottom];[top][bottom]vstack=shortest=1,$tags[both]" \
    -map '[play]' "${codec[@]}" "$work/Game.mp4" -map '[movie]' "${codec[@]}" "$work/Film.mp4" \
    -map '[both]' "${codec[@]}" "$work/Flight.mp4"
for file in Game Film Flight; do
    lines=$height
    if [[ $file == Flight ]]; then lines=$((height*2)); fi
    info=$(ffprobe -v error -count_frames -select_streams v:0 \
        -show_entries stream=codec_name,width,height,pix_fmt,r_frame_rate,nb_read_frames -of csv=p=0 "$work/$file.mp4")
    [[ "$info" == "h264,$width,$lines,yuv420p,24/1,$((frames+hold))" ]] || { echo "Invalid playback: $info" >&2; exit 1; }
    bytes=$(ffmpeg -v error -xerror -nostdin -i "$work/$file.mp4" -map 0:a:0 -f s16le - | wc -c)
    (( bytes>=(frames+hold)*8000 && bytes<(frames+hold)*8000+4096 ))
done
if [[ -n "$impact" ]]; then (cd "$impact" && sha256sum --quiet -c "$work/fields"); fi
mv "$work/"{Game.mp4,Film.mp4,Flight.mp4,Pursuit.wav,edit} "$dir/"
printf 'Finished %s/Flight.mp4\n' "$dir"
