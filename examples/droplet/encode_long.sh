#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${1:-}" in
    ""|--spheres|--eclipse) ;;
    *) echo "usage: $0 [--eclipse]" >&2; exit 2 ;;
esac
out=build/droplet/native
mkdir -p "$out"
examples/droplet/native/build.sh
python3 examples/droplet/score_long.py "$out/score.wav"
tmp=$(mktemp -d "$out/render.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
common=(-colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:a aac -b:a 256k -movflags +faststart)
build/native-film/film --width 3840 --height 1608 --frames 2880 --samples "${SAMPLES:-2}" |
    ffmpeg -y -nostdin -loglevel error -vaapi_device "${VAAPI_DEVICE:-/dev/dri/renderD128}" \
    -f rawvideo -pixel_format rgba -video_size 3840x1608 -framerate 24 -i pipe:0 -i "$out/score.wav" \
    -filter_complex '[0:v]scale=3840:1608:out_color_matrix=bt709,format=yuv420p,fade=in:d=1,fade=out:st=117:d=2.8,split=2[a][b];[a]format=nv12,hwupload[hi];[b]scale=1920:804:flags=lanczos,format=nv12,hwupload[lo]' \
    -map '[hi]' -map 1:a -c:v hevc_vaapi -qp 17 -tag:v hvc1 "${common[@]}" "$tmp/still-water-4k.mp4" \
    -map '[lo]' -map 1:a -c:v h264_vaapi -qp 16 "${common[@]}" "$tmp/still-water.mp4"
for name in still-water-4k still-water; do
    test "$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$tmp/$name.mp4")" = 2880
done
mv "$tmp/"*.mp4 "$out/"
