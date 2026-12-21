#!/bin/bash
# Called by film.sh. FFmpeg transports and encodes pixels and PCM. All art,
# lighting, editing, synthesis and mixing are authored in Flexscript.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(realpath "${1:?film directory}")
width=${2:?width}
height=${3:?height}
source examples/orbit/delivery.sh
work=$(mktemp -d "$dir/finish.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
compiler=${FLEXSCRIPT:-}
if [[ -z "$compiler" ]]; then
    if [[ -x "$dir/runtime/flexscript" ]]; then
        compiler="$dir/runtime/flexscript"
    else
        examples/orbit/compiler.sh "$work/flexscript"
        compiler="$work/flexscript"
    fi
fi
"$compiler" examples/tide/score.flex -o "$work/score"
"$work/score" --output "$work/Escapement.wav"
echo 'Assembling 16-bit negative and stereo score'
film_read_sections "$dir" "$width" "$height" 125 5 '%03d' 5 |
    film_write_master "$work" "$width" "$height" Tidekeeper Escapement
film_deliver "$work" "$dir" "$width" "$height" 125 Tidekeeper Escapement
