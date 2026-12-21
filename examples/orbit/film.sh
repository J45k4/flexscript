#!/bin/bash
# PERIAPSIS camera negative. One independently recoverable second per file.
# Usage: examples/orbit/film.sh [all|render|stills|finish] [output-directory]
set -euo pipefail
cd "$(dirname "$0")/../.."
mode=${1:-all}
case "$mode" in all|render|stills|finish) ;; *) echo "Use all, render, stills or finish" >&2; exit 2;; esac
dir=${2:-build/orbit/film}
mkdir -p "$dir"/{negative,logs}
dir=$(realpath "$dir")
cd "$dir"
exec 9>.film.lock
flock -n 9 || { echo "An Orbit job already owns $dir" >&2; exit 1; }
cd - >/dev/null
width=${WIDTH:-3840}
height=${HEIGHT:-1608}
samples=${SAMPLES:-40}
depth=${DEPTH:-3}
quality=${QUALITY:-2}
grid=${GRID:-96}
shutter=${SHUTTER:-165}
denoise=${DENOISE:-3}
for n in "$width" "$height" "$samples" "$depth" "$quality" "$grid" "$shutter" "$denoise"; do
    [[ "$n" =~ ^[0-9]+$ ]] || { echo 'Expected numeric render settings' >&2; exit 2; }
done
(( width >= 64 && height >= 32 && width % 2 == 0 && height % 2 == 0 )) || exit 2
rt="$dir/runtime"
if [[ ! -x "$rt/orbit" ]]; then
    [[ "$mode" != finish ]] || { echo 'Render the negative first' >&2; exit 2; }
    runtime=$(mktemp -d "$dir/runtime.XXXXXXXX")
    examples/orbit/build.sh "$runtime" orbit
    (cd "$runtime" && sha256sum orbit *.hsaco > hashes)
    mv -T "$runtime" "$rt"
fi
(cd "$rt" && sha256sum -c --quiet hashes)
base=(--kernels "$rt/" --width "$width" --height "$height" --fps 24 --quality "$quality" --grid "$grid" --denoise "$denoise")
camera=(--samples "$samples" --depth "$depth" --shutter "$shutter")
settings="$width $height 24 $samples $depth $shutter $quality $grid $denoise $(sha256sum < "$rt/hashes")"
if [[ -e "$dir/settings" ]]; then
    [[ "$(cat "$dir/settings")" == "$settings" ]] || { echo 'Settings differ from the existing negative. Choose a new output directory.' >&2; exit 2; }
else
    printf '%s\n' "$settings" > "$dir/settings"
fi
function check_negative {
    local count
    count=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=width,height,pix_fmt,nb_read_frames -of csv=p=0 "$1") || return 1
    [[ "$count" == "$width,$height,gbrp16le,24" ]]
}
function render_negative {
    local sec stem out
    for ((sec=0;sec<22;sec++)); do
        printf -v stem '%02d' "$sec"
        out="$dir/negative/$stem.mkv"
        if [[ -f "$out" ]] && check_negative "$out"; then continue; fi
        printf '%s  Rendering second %d of 22\n' "$(date -u +%T)" "$((sec+1))"
        # A fresh process bakes from the same clock, so a resumed or remote
        # chunk has exactly the same history as a local one.
        "$rt/orbit" "${base[@]}" "${camera[@]}" --start "$((sec*24))" --frames 24 --raw16 2>"$dir/logs/$stem.log" |
            ffmpeg -y -nostdin -loglevel error -f rawvideo -video_size "${width}x$height" -framerate 24 -pixel_format rgba64le -i - \
            -fps_mode passthrough -c:v ffv1 -level 3 -coder 1 -slicecrc 1 -threads 6 -pix_fmt gbrp16le "$out.part.mkv"
        check_negative "$out.part.mkv" || { echo "Bad negative $stem" >&2; exit 1; }
        mv "$out.part.mkv" "$out"
    done
    printf '%s  528 camera frames complete\n' "$(date -u +%T)"
}
function render_stills {
    local frame stamp
    for frame in approach rupture transit departure; do
        case "$frame" in approach) stamp=1700;; rupture) stamp=6400;; transit) stamp=13170;; departure) stamp=20150;; esac
        if [[ -s "$dir/$frame.png" && -s "$dir/$frame.exr" ]]; then continue; fi
        printf '%s  Rendering %s\n' "$(date -u +%T)" "$frame"
        "$rt/orbit" "${base[@]}" --time "$stamp" --samples "${STILL_SAMPLES:-128}" --depth 4 --shutter 24 \
            --capture "$dir/$frame.part.png" --exr "$dir/$frame.part.exr"
        mv "$dir/$frame.part.png" "$dir/$frame.png"
        mv "$dir/$frame.part.exr" "$dir/$frame.exr"
    done
}
if [[ "$mode" == render || "$mode" == all ]]; then render_negative; fi
if [[ "$mode" == stills || "$mode" == all ]]; then render_stills; fi
if [[ "$mode" == finish || "$mode" == all ]]; then
    examples/orbit/finish.sh "$dir" "$width" "$height"
fi
