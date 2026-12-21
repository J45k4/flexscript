#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=build/learned-test
compiler=${FLEXSCRIPT:-build/flexscript-rt}
if [[ $# -gt 1 || ( $# -eq 1 && $1 != --retrain ) ]]; then
    echo "Usage: $0 [--retrain]" >&2
    exit 2
fi
libs/render/path/build.sh "$work"
libs/render/learned/build.sh "$work"
for app in collect test evaluate; do
    "$compiler" "tests/learned/$app.flex" -o "$work/$app"
done
"$work/test"
if [[ $# -eq 1 ]]; then
    "$compiler" tests/learned/train.flex -o "$work/train"
    "$work/collect" train
    "$work/train"
    cmp libs/render/learned/weights.flex "$work/weights.flex"
    echo "Reproduced the checked-in model byte for byte"
fi
"$work/collect" test
"$work/evaluate"
