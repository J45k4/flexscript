#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
out=${1:-"$root/build/fluids-test"}
compiler=${FLEXSCRIPT:-"$root/build/flexscript-rt"}
mkdir -p "$out"
"$compiler" "$root/tests/fluids/air.flex" -o "$out/check-air"
"$out/check-air"
"$compiler" "$root/tests/fluids/thermal.flex" -o "$out/check-thermal"
"$out/check-thermal"
if [ "${PORTABLE_ONLY:-0}" = 1 ]; then exit 0; fi
"$root/libs/physics/fluids/build.sh" "$out"
"$compiler" "$root/tests/fluids/check.flex" -o "$out/check-fluids"
"$out/check-fluids" "$out/"
