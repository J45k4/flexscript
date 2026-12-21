#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
dir=${1:-build/raster-test}
mkdir -p "$dir"
compiler=${FLEXSCRIPT:-build/flexscript-rt}
for pass in clear setup ranges bin cover peel shade sky atmosphere effects; do
    "$compiler" --target rdna-gfx1201 "libs/render/raster/$pass.flex" -o "$dir/raster-$pass.hsaco"
done
