#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
dir=${1:-build/image/rdna}
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ -z ${FLEXSCRIPT:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
mkdir -p "$dir"
for pass in pixels convolve separable median histogram restore canny link box bilateral linear geometry; do
    "$compiler" --target rdna-gfx1201 "libs/image/rdna/$pass.flex" -o "$dir/im_$pass.hsaco"
done
