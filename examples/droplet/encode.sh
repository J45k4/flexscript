#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=build/droplet/native
mkdir -p "$out"
examples/droplet/native/build.sh
python3 examples/droplet/score.py "$out/short.wav"
tmp=$(mktemp -d "$out/short.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
build/native-film/short --width 1920 --height 804 --frames 576 --samples "${SAMPLES:-2}" |
    ffmpeg -y -nostdin -loglevel error -f rawvideo -pixel_format rgba -video_size 1920x804 \
        -framerate 24 -i pipe:0 -i "$out/short.wav" \
        -vf 'scale=1920:804:out_color_matrix=bt709,format=yuv420p,fade=in:d=0.48,fade=out:st=22.95:d=1.0' \
        -c:v libx264 -preset fast -crf 15 -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
        -c:a aac -b:a 256k -movflags +faststart "$tmp/droplet.mp4"
test "$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$tmp/droplet.mp4")" = 576
mv "$tmp/droplet.mp4" "$out/"
