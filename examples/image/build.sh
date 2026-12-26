#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=${1:-build/image}
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ -z ${FLEXSCRIPT:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
mkdir -p "$dir"
"$compiler" scripts/fleximage.flex -o "$dir/fleximage"
"$compiler" examples/image/inspect.flex -o "$dir/inspect"
"$compiler" examples/image/enhance.flex -o "$dir/enhance"
if [[ ${RDNA:-0} == 1 ]]; then
    export FLEXSCRIPT="$compiler"
    libs/image/rdna/build.sh "$dir/rdna"
    libs/video/rdna/build.sh "$dir/rdna"
    "$compiler" scripts/fleximage-rdna.flex -o "$dir/fleximage-rdna"
    "$compiler" examples/image/texture.flex -o "$dir/texture"
fi
