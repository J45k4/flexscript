#!/bin/bash
# Keep the original masters alongside this cut.
set -euo pipefail
cd "$(dirname "$0")/../.."
cut=rupture
if [[ ${1:-} == --structure ]]; then cut=structure; fi
out=build/droplet/$cut
mkdir -p "$out"
tmp=$(mktemp -d "$out/render.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
examples/droplet/native/build.sh
python3 examples/droplet/score_long.py "$tmp/score.wav"
{
    build/native-film/film --width 1920 --height 804 --frames 2760 --samples "${SAMPLES:-2}"
    # More shutter samples as the camera moves through the fragments.
    build/native-film/film --width 1920 --height 804 --time 115000 --frames 120 --samples "${FINAL_SAMPLES:-8}"
} |
    ffmpeg -y -nostdin -loglevel error -f rawvideo -pixel_format rgba -video_size 1920x804 \
        -framerate 24 -i pipe:0 -i "$tmp/score.wav" \
        -vf 'scale=1920:804:out_color_matrix=bt709,format=yuv420p,fade=in:d=1,fade=out:st=117:d=2.8' \
        -c:v libx264 -preset veryfast -crf 15 -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
        -c:a aac -b:a 256k -movflags +faststart "$tmp/$cut.mp4"
test "$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$tmp/$cut.mp4")" = 2880
mv "$tmp/$cut.mp4" "$out/"
