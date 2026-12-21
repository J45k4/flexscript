#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=build/geometry-test
mkdir -p "$work"
compiler=${FLEX_COMPILER:-build/flexscript-rt}
run_geometry() {
    "$compiler" "$1.flex" -o "$work/$2"
    "$work/$2"
}
for suite in fields voxels surface fracture interop; do
    run_geometry "tests/geometry/$suite" "$suite"
done
if [ "${1:-}" = --examples ]; then
    for demo in sculpt shatter; do
        run_geometry "libs/geometry/examples/$demo" "demo-$demo"
    done
    run_geometry tests/geometry/exports exports
fi
