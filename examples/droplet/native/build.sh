#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
dir=build/native-film
mkdir -p "$dir"
tmp=$(mktemp -d "$dir/build.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
if [ -z "${FLEXSCRIPT:-}" ]; then
    build/flexscript-head compiler/main.flex -o build/flexscript-rt
    FLEXSCRIPT=build/flexscript-rt
fi
export FLEXSCRIPT
for pass in sky fleet blast shards probe chrome breach; do
    "$FLEXSCRIPT" --target rdna-gfx1201 "examples/droplet/native/$pass.flex" -o "$tmp/$pass.hsaco"
done
for pass in accumulate bloom finish; do
    "$FLEXSCRIPT" --target rdna-gfx1201 "libs/render/rdna_film/$pass.flex" -o "$tmp/$pass.hsaco"
done
"$FLEXSCRIPT" examples/droplet/feature.flex -o "$tmp/film"
"$FLEXSCRIPT" examples/droplet/main.flex -o "$tmp/short"
"$FLEXSCRIPT" examples/droplet/ignition.flex -o "$tmp/ignition"
"$FLEXSCRIPT" examples/droplet/native/bake-hull.flex -o "$tmp/bake-hull"
"$tmp/bake-hull" "$tmp/hull.bin" "$tmp/edges.bin"
libs/render/rdna_bake/bake.sh
mv "$tmp/"* "$dir/"
