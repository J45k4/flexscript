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
# Use the same clip independently of Tidekeeper, in the two general-purpose applications.
export SDL_VIDEO_DRIVER=dummy SDL_VIDEODRIVER=dummy
asset=(--asset "$d/water.abc" --animation 0 --scene "$d/cache.studio")
"$b/editor" "${asset[@]}" --time 83 --snapshot --variance --scale 1 --samples 2 --render-to "$d/baked"
"$b/orbit" "${asset[@]}" --time 83 --variance --width 920 --height 574 --samples 2 --capture "$d/cli.png"
cmp "$d/cli.png" "$d/baked-83.png"
"$b/orbit" "${asset[@]}" --time 0 --variance --width 920 --height 574 --samples 2 --capture "$d/first.png"
! cmp -s "$d/cli.png" "$d/first.png" || exit 1
echo 'Live simulation, Alembic playback, three-pose shutter, range rendering and Studio passed.'
