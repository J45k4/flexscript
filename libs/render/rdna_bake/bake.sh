#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
src=libs/render/rdna_bake
b=build/rdna_bake
out=build/droplet/rdna
mkdir -p "$b" "$out"
compiler=${FLEXSCRIPT:-build/flexscript-pipelines}
for kernel in trace visibility bounce resolve; do
    "$compiler" --target rdna-gfx1201 "$src/$kernel.flex" -o "$b/$kernel.hsaco"
done
"$compiler" "$src/bake.flex" -o "$b/bake"
"$b/bake"
if [ "${1:-}" = --check ]; then
    "$compiler" "$src/formation.flex" -o "$b/formation"
    "$b/formation" > "$b/positions"
    python3 "$src/check.py"
fi
mv "$b/light.rgba" "$out/light.rgba"
