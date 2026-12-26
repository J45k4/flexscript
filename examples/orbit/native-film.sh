#!/usr/bin/env bash
# Resumable 16-bit Orbit render and native MP4 finish. No external codec,
# container or audio tools. HDR preserves scene-linear data through fades.
set -euo pipefail
cd "$(dirname "$0")/../.."
mode=${1:-all}
case "$mode" in all|render|finish) ;; *) echo 'Use all, render or finish' >&2; exit 2;; esac
codec=${CODEC:-high}
encoder=${ENCODER:-cpu}
if [[ -n ${RDNA:-} ]]; then
    [[ -z ${ENCODER:-} || $encoder == rdna ]] || { echo 'RDNA needs ENCODER=rdna' >&2; exit 2; }
    encoder=rdna
fi
case "$encoder/$codec" in
    cpu/high|cpu/h264|cpu/hevc|cpu/hevc10|cpu/av1|rdna/h264|vcn/high|vcn/h264|vcn/hevc|vcn/hevc10|vcn/av1) ;;
    *) echo "Unsupported ENCODER=$encoder CODEC=$codec" >&2; exit 2;;
esac
format=rgba64le
raw=--raw16
if [[ $codec == hevc10 ]]; then format=scene-rgba64le; raw=--raw-scene; fi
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
# Keep the original identifier for existing SDR negatives. A display curve
# is irreversible, so require a separate scene-linear negative for HDR10.
if [[ $codec == hevc10 ]]; then settings+=" $format"; fi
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
        out="$dir/negative/$stem.$format"
        if [[ ! -e "$out" ]]; then
            [[ $1 == render ]] || { echo "Missing camera negative $out" >&2; return 1; }
            printf '%s  Rendering second %d of 22\n' "$(date -u +%T)" "$((sec+1))"
            "$rt/orbit" --kernels "$rt/" --width "$width" --height "$height" --fps 24 \
                --quality "$quality" --grid "$grid" --denoise "$denoise" --samples "$samples" \
                --depth "$depth" --shutter "$shutter" --start "$((sec*24))" --frames 24 "$raw" \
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
tool=scripts/flexvideo-static.flex
label=$codec
if [[ $encoder != cpu ]]; then
    tool=scripts/flexvideo.flex
    label=$codec-$encoder
fi
"$compiler" "$tool" -o "$work/flexvideo"
track=${SOUNDTRACK:-"$dir/Return-Vector.wav"}
if [[ -z "${SOUNDTRACK:-}" && ! -s "$track" ]]; then
    "$compiler" examples/orbit/score.flex -o "$work/score"
    "$work/score" --output "$track"
fi
args=(--encoder "$encoder" --codec "$codec" --width "$width" --height "$height" --input "$format"
      --frames 600 --keyint 48 --fps 24 --qp "${QP:-18}" --audio "$track"
      --audio-bitrate "${AUDIO_BITRATE:-320000}" --async 3 --output "$work/Periapsis.mp4")
if [[ $codec == high && $encoder == cpu ]]; then args+=(--bframes "${BFRAMES:-2}"); fi
if [[ -n ${BITRATE:-} ]]; then args+=(--bitrate "$BITRATE"); fi
if [[ $encoder == rdna ]]; then args+=(--kernels "${RDNA:-$rt}"); fi
if [[ $encoder == vcn && -n ${VCN_DEVICE:-} ]]; then args+=(--device "$VCN_DEVICE"); fi
echo 'Finishing 528 camera frames, 72 title frames and stereo AAC'
native_sections read | "$work/titles" --input "$format" --width "$width" --height "$height" --lead 528 |
    "$work/flexvideo" encode "${args[@]}"
info=$("$work/flexvideo" info "$work/Periapsis.mp4")
for value in frames=600 duration_ticks=600 timescale=24 audio_rate=48000 audio_channels=2 audio_samples=1200000; do
    grep -Fxq "$value" <<< "$info" || { echo "Unexpected movie metadata $info" >&2; exit 1; }
done
[[ $("$work/flexvideo" pcm "$work/Periapsis.mp4" | wc -c) == 4800000 ]]
words=1
if [[ $codec == hevc10 ]]; then
    words=2
    grep -Fxq 'hdr10=1' <<< "$info"
    grep -Fxq 'bit_depth=10' <<< "$info"
elif [[ $codec == av1 ]]; then
    grep -Fxq 'codec=av1' <<< "$info"
fi
[[ $("$work/flexvideo" yuv "$work/Periapsis.mp4" | wc -c) == $((width*height*900*words)) ]]
mv -f "$work/Periapsis.mp4" "$dir/Periapsis-$label.mp4"
printf 'Finished %s/Periapsis-%s.mp4\n' "$dir" "$label"
