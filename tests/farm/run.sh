#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
compiler=${FLEX_COMPILER:-build/flexscript-rt}
mkdir -p build/farm-test
work=$(mktemp -d build/farm-test/run.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
"$compiler" examples/farm/main.flex -o "$work/farm"
"$compiler" tests/farm/fixtures/renderer.flex -o "$work/fixture renderer"
"$compiler" tests/farm/suite.flex -o "$work/suite"
"$work/suite" "$work"
