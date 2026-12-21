#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
dir=${1:-build/orbit}
mkdir -p "$dir"
compiler=${FLEXSCRIPT:-build/flexscript-rt}
for pass in camera trace walk photon deposit gather emitter sky surface guides light shadow scatter integrate deep-tap filter variance pyramid-pass print diffraction jet volume gas-shadow; do
    "$compiler" --target rdna-gfx1201 "libs/render/path/$pass.flex" -o "$dir/$pass.hsaco"
done
