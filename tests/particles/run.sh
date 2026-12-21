#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=build/particles-test
mkdir -p "$work"
for suite in grid adapt contact liquid dynamics rigid render field demo; do
    "${FLEXSCRIPT:-build/flexscript-rt}" "tests/particles/$suite.flex" -o "$work/$suite-tests"
    "$work/$suite-tests" "$@"
done
