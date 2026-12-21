#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=build/comp-test
mkdir -p "$d"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ ! -x "$compiler" ]] && ! command -v "$compiler" >/dev/null; then
    compiler=$d/flexscript
    examples/orbit/compiler.sh "$compiler"
fi
for test in operations graph exr read; do
    "$compiler" "tests/compositor/$test.flex" -o "$d/$test-tests"
    "$d/$test-tests" -v
done
"$compiler" examples/orbit/grade.flex -o "$d/grade"
"$d/grade" --input "$d/points.exr" --save-deep "$d/copy.exr" --save-exr "$d/from-deep.exr"
cmp "$d/copy.exr" "$d/points.exr"
if [[ ${INTEROP:-0} == 1 ]]; then
    python3 tests/compositor/interop.py "$d/grade"
fi
