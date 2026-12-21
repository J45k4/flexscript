#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
dir=${1:-build/learned-test}
mkdir -p "$dir"
compiler=${FLEXSCRIPT:-build/flexscript-rt}
for pass in gather infer; do
    "$compiler" --target rdna-gfx1201 "libs/render/learned/$pass.flex" -o "$dir/learned-$pass.hsaco"
done
