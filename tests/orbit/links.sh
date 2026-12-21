#!/bin/bash
set -euo pipefail
b=${ORBIT_DIR:-build/orbit}
d=${1:?test directory}
dir="$d/linked"
mkdir -p "$dir/assets"
cp "$d/motion/water.abc" tests/assets/fixtures/{concave.obj,finishes.mtl,pose.gltf} "$dir/assets/"
cp "$d/glass.glb" "$dir/assets/panel.glb"
ln -s water.abc "$dir/assets/alias.abc"
ln -s assets "$dir/alias"
export SDL_VIDEODRIVER=dummy SDL_VIDEO_DRIVER=dummy
"${FLEXSCRIPT:-build/orbit/flexscript}" tests/orbit/links.flex -o "$d/links"
"$d/links" "$dir/Test.studio" "$(realpath "$dir/assets/water.abc")"
settings=(--time 83 --samples 2 --depth 2 --variance)
"$b/orbit" --scene "$dir/Test.studio" "${settings[@]}" --width 920 --height 574 --capture "$d/linked.png"
mv "$dir" "$d/relocated"
dir="$d/relocated"
"$b/editor" --scene "$dir/Test.studio" "${settings[@]}" --snapshot --scale 1 --render-to "$d/new"
cmp "$d/new-83.png" "$d/linked.png"
"$b/editor" --scene "$dir/attached.studio" --attach assets/concave.obj
cp "$dir/attached.studio" "$d/previous"
if "$b/editor" --scene "$dir/attached.studio" --attach missing.glb 2>/dev/null; then exit 1; fi
cmp "$d/previous" "$dir/attached.studio"
"$b/editor" --scene "$dir/attached.studio" --attach assets/pose.gltf --clip 0 --capture "$d/both.png"
"$b/orbit" --scene "$dir/attached.studio" --raster --width 251 --height 101 --capture "$d/both-raster.png"
"$b/export" --scene "$dir/attached.studio" --time 83 --glb "$d/attached.glb"
"$b/orbit" --asset "$d/attached.glb" --raster --width 251 --height 101 --capture "$d/roundtrip.png"
echo 'Relocated mixed project and editor attachments passed.'
