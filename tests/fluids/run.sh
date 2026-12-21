#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
out=${1:-"$root/build/fluids-test"}
compiler=${FLEXSCRIPT:-"$root/build/flexscript-rt"}
"$root/libs/physics/fluids/build.sh" "$out"
"$compiler" "$root/tests/fluids/check.flex" -o "$out/check-fluids"
"$out/check-fluids" "$out/"
