#!/usr/bin/env bash
# Build the native reader, device benchmark and movie-on-a-mesh example.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=${1:-build/video/rdna}
mkdir -p "$dir"
out=$(mktemp -d "$dir/compile.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
if [[ -z ${FLEXSCRIPT:-} ]]; then
    examples/orbit/compiler.sh "$out/flexscript"
    FLEXSCRIPT="$out/flexscript"
fi
export FLEXSCRIPT
libs/video/rdna/build.sh "$out"
libs/render/raster/build.sh "$out"
libs/render/path/build.sh "$out"
"$FLEXSCRIPT" examples/video/main.flex -o "$out/screen"
"$FLEXSCRIPT" scripts/bench-video-rdna.flex -o "$out/bench"
"$FLEXSCRIPT" scripts/bench-video-encode.flex -o "$out/bench-encode"
"$FLEXSCRIPT" scripts/flexvideo.flex -o "$out/flexvideo"
"$FLEXSCRIPT" scripts/flexvideo-static.flex -o "$out/flexvideo-static"
mv -f -- "$out/"* "$dir/"
printf 'Built video tools and RDNA kernels in %s\n' "$dir"
