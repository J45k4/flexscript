#!/usr/bin/env bash
# Resumable 16-bit Orbit render and native 8-bit MP4 finish. No external
# codec, container or audio tools. Sections contain packed RGBA64LE frames.
set -euo pipefail
cd "$(dirname "$0")/../.."
mode=${1:-all}
case "$mode" in all|render|finish) ;; *) echo 'Use all, render or finish' >&2; exit 2;; esac
dir=${2:-build/orbit/native-film}
mkdir -p "$dir"/{negative,logs}
dir=$(realpath "$dir")
exec 9>"$dir/.native-film.lock"
flock -n 9 || { echo "Another job owns $dir" >&2; exit 1; }
width=${WIDTH:-1920}
height=${HEIGHT:-804}
samples=${SAMPLES:-40}
depth=${DEPTH:-3}
quality=${QUALITY:-2}
grid=${GRID:-96}
shutter=${SHUTTER:-165}
denoise=${DENOISE:-3}
rt="$dir/runtime"
for n in "$width" "$height" "$samples" "$depth" "$quality" "$grid" "$shutter" "$denoise"; do
    [[ "$n" =~ ^[0-9]+$ ]] || { echo 'Expected numeric render settings' >&2; exit 2; }
done
(( width >= 64 && width <= 8192 && height >= 32 && height <= 8192 &&
   width % 2 == 0 && height % 2 == 0 && width * height <= 16777216 )) || exit 2
if [[ ! -x "$rt/orbit" ]]; then
    [[ "$mode" != finish ]] || { echo 'Render the negative first' >&2; exit 2; }
    runtime=$(mktemp -d "$dir/runtime.XXXXXXXX")
    examples/orbit/build.sh "$runtime" orbit
    (cd "$runtime" && sha256sum orbit *.hsaco > hashes)
    mv -T "$runtime" "$rt"
fi
(cd "$rt" && sha256sum -c --quiet hashes)
settings="$width $height 24 $samples $depth $shutter $quality $grid $denoise $(sha256sum < "$rt/hashes")"
if [[ -f "$dir/settings" ]]; then
    [[ $(cat "$dir/settings") == "$settings" ]] || {
        echo 'Settings differ from the existing negative. Choose a new directory.' >&2; exit 2;
    }
else
    printf '%s\n' "$settings" > "$dir/settings"
fi

function native_sections {
    local sec stem out
    for ((sec=0;sec<22;sec++)); do
        printf -v stem '%02d' "$sec"
        out="$dir/negative/$stem.rgba64le"
        if [[ ! -e "$out" ]]; then
            [[ $1 == render ]] || { echo "Missing camera negative $out" >&2; return 1; }
            printf '%s  Rendering second %d of 22\n' "$(date -u +%T)" "$((sec+1))"
            "$rt/orbit" --kernels "$rt/" --width "$width" --height "$height" --fps 24 \
                --quality "$quality" --grid "$grid" --denoise "$denoise" --samples "$samples" \
                --depth "$depth" --shutter "$shutter" --start "$((sec*24))" --frames 24 --raw16 \
                > "$out.part" 2> "$dir/logs/$stem.log" || return 1
            [[ $(stat -c %s "$out.part") == $((width*height*8*24)) ]] || return 1
            mv -f "$out.part" "$out" || return 1
        fi
        [[ $(stat -c %s "$out") == $((width*height*8*24)) ]] || { echo "Bad section $out" >&2; return 1; }
        if [[ $1 == read ]]; then cat "$out" || return 1; fi
    done
}
if [[ "$mode" != finish ]]; then native_sections render; fi
if [[ "$mode" == render ]]; then exit 0; fi
compiler=${FLEXSCRIPT:-"$rt/flexscript"}
work=$(mktemp -d "$dir/finish.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
if [[ ! -x "$compiler" ]] && ! command -v "$compiler" >/dev/null; then
    examples/orbit/compiler.sh "$work/flexscript"
    compiler="$work/flexscript"
fi
"$compiler" examples/orbit/titles.flex -o "$work/titles"
codec=${CODEC:-high}
case "$codec" in high|h264|hevc) ;; *) echo 'Use CODEC=high, h264 or hevc' >&2; exit 2;; esac
tool=scripts/flexvideo-static.flex
label=$codec
if [[ -n ${RDNA:-} ]]; then
    [[ $codec == h264 ]] || { echo 'RDNA recording requires CODEC=h264' >&2; exit 2; }
    tool=scripts/flexvideo.flex
    label=h264-rdna
fi
"$compiler" "$tool" -o "$work/flexvideo"
track=${SOUNDTRACK:-"$dir/Return-Vector.wav"}
if [[ -z "${SOUNDTRACK:-}" && ! -s "$track" ]]; then
    "$compiler" examples/orbit/score.flex -o "$work/score"
    "$work/score" --output "$track"
fi
args=(--codec "$codec" --width "$width" --height "$height" --input rgba64le
      --frames 600 --keyint 48 --fps 24 --qp "${QP:-18}" --audio "$track"
      --audio-bitrate "${AUDIO_BITRATE:-320000}" --async 3 --output "$work/Periapsis.mp4")
if [[ "$codec" == high ]]; then args+=(--bframes "${BFRAMES:-2}"); fi
if [[ -n ${BITRATE:-} ]]; then args+=(--bitrate "$BITRATE"); fi
if [[ -n ${RDNA:-} ]]; then args+=(--rdna "$RDNA"); fi
echo 'Finishing 528 camera frames, 72 title frames and stereo AAC'
native_sections read | "$work/titles" --width "$width" --height "$height" --lead 528 |
    "$work/flexvideo" encode "${args[@]}"
info=$("$work/flexvideo" info "$work/Periapsis.mp4")
for value in frames=600 duration_ticks=600 timescale=24 audio_rate=48000 audio_channels=2 audio_samples=1200000; do
    grep -Fxq "$value" <<< "$info" || { echo "Unexpected movie metadata $info" >&2; exit 1; }
done
[[ $("$work/flexvideo" pcm "$work/Periapsis.mp4" | wc -c) == 4800000 ]]
[[ $("$work/flexvideo" yuv "$work/Periapsis.mp4" | wc -c) == $((width*height*900)) ]]
mv -f "$work/Periapsis.mp4" "$dir/Periapsis-$label.mp4"
printf 'Finished %s/Periapsis-%s.mp4\n' "$dir" "$label"
