#!/bin/bash
# Exercise both complete finishes, including the native score and title
# tools, on tiny independent film sections. Also reject a short negative.
set -euo pipefail
cd "$(dirname "$0")/../.."
d=${1:?test directory}/delivery
mkdir -p "$d"/{orbit,tide}/negative
source examples/orbit/delivery.sh
function make_section {
    ffmpeg -y -v error -xerror -nostdin -f lavfi -i "testsrc=size=96x54:rate=24" -frames:v "$1" \
        -fps_mode passthrough -c:v ffv1 -pix_fmt gbrp16le -threads 2 -level 3 -coder 1 -slicecrc 1 "$2"
}
make_section 5 "$d/short.mkv"
make_section 24 "$d/long.mkv"
for i in {0..21}; do printf -v stem '%02d' "$i"; ln "$d/long.mkv" "$d/orbit/negative/$stem.mkv"; done
for ((i=0;i<125;i+=5)); do printf -v stem '%03d' "$i"; ln "$d/short.mkv" "$d/tide/negative/$stem.mkv"; done
if film_read_sections "$d/tide" 96 54 24 24 '%03d' 1 >/dev/null 2>&1; then exit 1; fi
echo '96 54 24' > "$d/tide/settings"
examples/tide/film.sh finish "$d/tide"
examples/orbit/finish.sh "$d/orbit" 96 54
for film in "$d/orbit/Periapsis" "$d/tide/Tidekeeper"; do
    for file in "$film"{-master.mkv,-10bit.mp4,.mp4}; do
        tags=$(ffprobe -v error -select_streams v:0 -of csv=p=0 \
            -show_entries stream=color_range,color_space,color_transfer,color_primaries "$file")
        expected=tv,bt709,bt709,bt709
        if [[ $file == *.mkv ]]; then expected=pc,gbr,bt709,bt709; fi
        [[ $tags == "$expected" ]] || { echo "Unexpected color tags in $file ($tags)" >&2; exit 1; }
    done
done
ln "$d/orbit/Return-Vector.wav" "$d/"
ln "$d/tide/Escapement.wav" "$d/"
python3 tests/orbit/audio.py "$d"
