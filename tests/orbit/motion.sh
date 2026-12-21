#!/bin/bash
# Called by run.sh in a private, already-created check directory.
set -euo pipefail
b=build/orbit
d=${1:?test directory}/motion
mkdir -p "$d"
"${FLEXSCRIPT:-$b/flexscript}" tests/orbit/cache.flex -o "$d/verify"
for kind in centre open close; do
    case "$kind" in
        centre) dest="$d"; start=94 ;;
        open) dest="$d/open"; start=93 ;;
        close) dest="$d/close"; start=95 ;;
    esac
    mkdir -p "$dest"
    for layer in water grains silk; do
        settings=(--layer "$layer" --start "$start" --step 4 --frames 3 --fps 24 --cell 19)
        "$b/tide-bake" "${settings[@]}" --output "$dest/$layer.abc" >"$dest/$layer.frames"
        if [[ $kind == centre ]]; then
            "$d/verify" "${settings[@]}" --input "$dest/$layer.abc" >"$dest/$layer.verify"
            cut -d' ' -f1-3 "$dest/$layer.verify" | cmp "$dest/$layer.frames" -
        fi
    done
done
if [[ ${BLENDER:-0} == 1 ]]; then
    blender --background --factory-startup --python-exit-code 1 --python tests/orbit/cache.py -- "$d"
fi
settings=(--shot glide --width 181 --height 103 --variance --depth 3 --samples 6 --photons 2048)
cache=(--cache "$d" --origin 94)
app="$b/tidekeeper"
"$app" "${settings[@]}" --time 98 --cell 19 --capture "$d/live.png" --save-edit "$d/Glide.cine"
"$app" "${settings[@]}" "${cache[@]}" --frame 1 --capture "$d/held.png" --edit "$d/Glide.cine"
cmp "$d/live.png" "$d/held.png"
"$app" "${settings[@]}" "${cache[@]}" --frame 1 --blur --capture "$d/blur.png" --exr "$d/blur.exr"
! cmp -s "$d/live.png" "$d/blur.png" || exit 1
"$app" "${settings[@]}" "${cache[@]}" --frame 1 --frames 2 --blur --raw16 >"$d/both.rgba"
[[ $(stat --format=%s "$d/both.rgba") == $((181*103*8*2)) ]]
"$app" "${settings[@]}" "${cache[@]}" --frame 2 --blur --raw16 >"$d/tail.rgba"
tail -c "$((181*103*8))" "$d/both.rgba" | cmp "$d/tail.rgba" -
"$app" "${cache[@]}" --frames 2 --raster --raw --width 187 --height 99 >"$d/preview.rgba"
[[ $(stat --format=%s "$d/preview.rgba") == $((187*99*4*2)) ]]
if "$app" "${cache[@]}" --frame 3 --capture "$d/bad.png" 2>/dev/null; then exit 1; fi
if "$app" "${cache[@]}" --frame 2 --blur --samples 5 --capture "$d/bad.png" 2>/dev/null; then exit 1; fi
# Inspect the actual exported meshes so turntable motion cannot hide a frozen pose.
asset=(--asset "$d/water.abc" --animation 0)
for ms in 0 1 83 1000; do
    "$b/export" --world "${asset[@]}" --time "$ms" --glb "$d/water-$ms.glb"
done
cmp "$d/water-0.glb" "$d/water-1.glb"
cmp "$d/water-83.glb" "$d/water-1000.glb"
! cmp -s "$d/water-0.glb" "$d/water-83.glb" || exit 1
"$b/orbit" "${asset[@]}" --time 83 --variance --width 241 --height 127 --samples 2 --capture "$d/clip.png"
# Export the room and camera from the same rail used for the cached exposure.
writer="$b/tide-export"
"$writer" --edit "$d/Glide.cine" --camera "$d/Glide.tsv" --hall-glb "$d/Observatory.glb"
"$writer" --camera "$d/default.tsv"
cmp "$d/default.tsv" "$d/Glide.tsv"
awk -F '\t' 'NF != 17 || (NR > 1 && ($1 != NR-2 || $2 != 2+4*$1 || $15 <= 0)) {exit 1}
    END {if (NR != 126) exit 1}' "$d/Glide.tsv"
"$b/orbit" --asset "$d/Observatory.glb" --raster --width 192 --height 108 --capture "$d/hall.png"
if "$writer" 2>/dev/null; then exit 1; fi
if "$writer" --camera "$d/Glide.tsv" --hall-glb "$d/Glide.tsv" 2>/dev/null; then exit 1; fi
if "$writer" --edit "$d/Glide.cine" --hall-glb "$d/bad.glb" 2>/dev/null; then exit 1; fi
if "$writer" --edit "$d/hall.png" --camera "$d/Glide.tsv" --hall-glb "$d/bad.glb" 2>/dev/null; then exit 1; fi
cmp "$d/default.tsv" "$d/Glide.tsv"
[[ ! -e "$d/bad.glb" ]]
echo 'Live simulation, Alembic playback, three-pose shutter, range rendering and camera export passed.'
