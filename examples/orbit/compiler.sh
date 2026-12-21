#!/bin/bash
# Prepare a local compiler. A published seed may predate the annotations
# in the compiler sources. Use the same erased core as scripts/bootstrap.flex.
set -euo pipefail
cd "$(dirname "$0")/../.."
target=${1:?expected compiler output file}
parent=$(dirname "$target")
mkdir -p "$parent"
work=$(mktemp -d "$parent/seed.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
seed=${FLEX_SEED:-}
if [[ -z "$seed" ]]; then
    for candidate in build/stage2 build/flexscript-head build/flexscript-rt flexscript; do
        if command -v "$candidate" >/dev/null; then seed="$candidate"; break; fi
    done
fi
if [[ -z "$seed" ]]; then
    echo 'Set FLEX_SEED to an installed full Flexscript compiler or FLEXSCRIPT to a compiler built from this checkout.' >&2
    exit 1
fi
"$seed" scripts/bootstrap.flex -o "$work/flatten"
"$work/flatten" --emit-core-source "$work/core.flex"
"$seed" "$work/core.flex" -o "$work/core"
"$work/core" compiler/main.flex -o "$work/stage1"
"$work/stage1" compiler/main.flex -o "$work/stage2"
"$work/stage2" compiler/main.flex -o "$work/stage3"
cmp "$work/stage2" "$work/stage3"
mv -f -- "$work/stage3" "$target"
