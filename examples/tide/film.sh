#!/bin/bash
# Recoverable five-frame sections of the 125-frame, 24 fps Tidekeeper shot.
# Usage: examples/tide/film.sh [all|render|finish] [output-directory] [cache-directory]
set -euo pipefail
cd "$(dirname "$0")/../.."
mode=${1:-all}
case "$mode" in all|render|finish) ;; *) echo 'Use all, render or finish' >&2; exit 2;; esac
dir=${2:-build/orbit/tide/film}
cache=${3:-build/orbit/tide/motion}
mkdir -p "$dir"/{negative,logs}
dir=$(realpath "$dir")
exec 9>"$dir/.film.lock"
flock -n 9 || { echo "A render already owns $dir" >&2; exit 1; }
width=${WIDTH:-1920}
height=${HEIGHT:-1080}
samples=${SAMPLES:-42}
depth=${DEPTH:-6}
photons=${PHOTONS:-32768}
for n in "$width" "$height" "$samples" "$depth" "$photons"; do
    [[ "$n" =~ ^[0-9]+$ ]] || { echo 'Expected numeric render settings' >&2; exit 2; }
done
(( width >= 64 && height >= 32 && width % 2 == 0 && height % 2 == 0 && samples >= 3 && samples % 3 == 0 )) || exit 2
rt="$dir/runtime"
function check_negative {
    local info
    info=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=width,height,pix_fmt,nb_read_frames -of csv=p=0 "$1") || return 1
    [[ "$info" == "$width,$height,gbrp16le,5" ]]
}
if [[ "$mode" != finish ]]; then
    cache=$(realpath "$cache")
    # Keep the shot, compiler and all device programs independent of later builds.
    if [[ ! -x "$rt/tidekeeper" ]]; then
        runtime=$(mktemp -d "$dir/runtime.XXXXXXXX")
        examples/orbit/build.sh "$runtime" tidekeeper
        (cd "$runtime" && sha256sum tidekeeper *.hsaco > hashes)
        mv -T "$runtime" "$rt"
    fi
    (cd "$rt" && sha256sum -c --quiet hashes)
    digest=$(cd "$cache" && sha256sum {,open/,close/}{water,grains,silk}.abc | sha256sum)
    settings="$width $height 24 $samples $depth $photons $digest $(sha256sum < "$rt/hashes")"
    if [[ -e "$dir/settings" ]]; then
        [[ "$(cat "$dir/settings")" == "$settings" ]] || { echo 'Cache or settings changed. Choose a new output directory.' >&2; exit 2; }
    else
        printf '%s\n' "$settings" > "$dir/settings"
    fi
    camera=(--kernels "$rt/" --cache "$cache" --width "$width" --height "$height" --samples "$samples"
        --depth "$depth" --photons "$photons" --shot glide --blur --variance --raw16)
    for ((start=0; start<125; start+=5)); do
        printf -v stem '%03d' "$start"
        out="$dir/negative/$stem.mkv"
        if [[ -f "$out" ]] && check_negative "$out"; then continue; fi
        printf '%s  Tidekeeper frames %d–%d of 0–124\n' "$(date -u +%T)" "$start" "$((start+4))"
        "$rt/tidekeeper" "${camera[@]}" --frame "$start" --frames 5 --save-edit "$dir/Glide.cine" 2>"$dir/logs/$stem.log" |
            ffmpeg -y -nostdin -loglevel error -f rawvideo -video_size "${width}x$height" -framerate 24 -pixel_format rgba64le -i - \
            -fps_mode passthrough -c:v ffv1 -level 3 -coder 1 -slicecrc 1 -threads 5 -pix_fmt gbrp16le "$out.part.mkv"
        check_negative "$out.part.mkv" || { echo "Invalid frames at $start" >&2; exit 1; }
        mv "$out.part.mkv" "$out"
    done
    printf '%s  125 camera frames complete\n' "$(date -u +%T)"
fi
if [[ "$mode" != render ]]; then
    read -r width height _ < "$dir/settings"
    examples/tide/finish.sh "$dir" "$width" "$height"
fi
