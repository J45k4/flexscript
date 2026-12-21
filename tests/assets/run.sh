#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=build/asset-test
mkdir -p "$work/maps"
compiler=${FLEX_COMPILER:-build/flexscript-rt}
ln -sfn 'tri data.bin' "$work/asset-link.bin"
for suite in import malformed animation geometry layers fracture exchange volumes cook inspect; do
    "$compiler" "tests/assets/$suite.flex" -o "$work/$suite"
    "$work/$suite"
done
