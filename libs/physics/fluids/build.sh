#!/bin/sh
set -eu
if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    echo "usage: $0 outputdir" >&2
    exit 2
fi
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
compiler=${FLEXSCRIPT:-"$src/../../../build/flexscript-rt"}
mkdir -p "$1"
for kernel in transfer source carry curl forces divergence pressure project speed mark expand transport thermal probe; do
    "$compiler" --target rdna-gfx1201 "$src/kernels/$kernel.flex" -o "$1/gas-$kernel.hsaco"
done
