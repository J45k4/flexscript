#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=build/droplet/ignition
mkdir -p "$out"
tmp=$(mktemp -d "$out/render.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
examples/droplet/native/build.sh
python3 examples/droplet/score_long.py "$tmp/score.wav"
# Align the release strike with the launch at 7.875 s, the hull impact
# with 14 s and the accelerando with 47 s. Overlap the two score edits.
ffmpeg -v error -i "$tmp/score.wav" -filter_complex '
 [0:a]asplit=3[a][b][c];
 [a]atrim=start=20.625:end=31.875,asetpts=PTS-STARTPTS,afade=in:d=0.6[x];
 [b]atrim=start=44.75:end=80.125,asetpts=PTS-STARTPTS[y];
 [c]atrim=start=90.875,asetpts=PTS-STARTPTS[z];
 [x][y]acrossfade=d=0.5[q];[q][z]acrossfade=d=0.25' "$tmp/edit.wav"
shot() {
    build/native-film/ignition --width 1920 --height 804 --time "$1" --frames "$2" --samples "$3"
}
{
    shot 0 180 2
    shot 7500 12 12
    shot 8000 72 3
    shot 11000 72 5
    shot 14000 768 2
    shot 46000 24 8
    shot 47000 552 2
    shot 70000 120 8
} | ffmpeg -y -nostdin -loglevel error -f rawvideo -pixel_format rgba -video_size 1920x804 \
    -framerate 24 -i pipe:0 -i "$tmp/edit.wav" \
    -vf 'scale=1920:804:out_color_matrix=bt709,format=yuv420p,fade=in:d=0.6,fade=out:st=72:d=2.8' \
    -c:v libx264 -preset veryfast -crf 15 -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -c:a aac -b:a 256k -movflags +faststart "$tmp/ignition.mp4"
test "$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$tmp/ignition.mp4")" = 1800
mv "$tmp/ignition.mp4" "$out/"
