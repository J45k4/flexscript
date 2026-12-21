#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
src=libs/render/rdna_mesh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
compiler=${FLEXSCRIPT:-build/flexscript-rt}
"$compiler" --target rdna-gfx1201 "$src/kernel.flex" -o "$tmp/kernel.hsaco"
"$compiler" "$src/test.flex" -o "$tmp/test"
python3 "$src/reference.py" > "$tmp/data"
"$tmp/test" "$tmp/data" "$tmp/kernel.hsaco"
"$compiler" --target rdna-gfx1201 "$src/hardware-kernel.flex" -o "$tmp/hardware.hsaco"
python3 "$src/reference.py" --hardware > "$tmp/hardware-data"
"$tmp/test" "$tmp/hardware-data" "$tmp/hardware.hsaco" --hardware
