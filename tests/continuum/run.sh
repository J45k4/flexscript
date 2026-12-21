#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=build/continuum-test
mode=${FEM_LOWERING_MODE:-hardware}
mkdir -p "$work"
for suite in mechanics thermal contact demo checkpoint; do
    "${FLEXSCRIPT:-build/flexscript-rt}" --lowering-mode "$mode" "tests/continuum/$suite.flex" -o "$work/$suite-$mode-tests"
    "$work/$suite-$mode-tests" "$@"
done
