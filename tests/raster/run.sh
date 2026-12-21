#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=build/raster-test
compiler=${FLEXSCRIPT:-build/flexscript-rt}
libs/render/raster/build.sh "$dir"
"$compiler" tests/raster/check.flex -o "$dir/check"
"$dir/check" "$dir"
for check in "$@"; do
    case "$check" in
        --path)
            libs/render/path/build.sh "$dir"
            "$compiler" tests/raster/shared.flex -o "$dir/shared"
            "$dir/shared" "$dir"
            ;;
        --bench)
            "$compiler" tests/raster/bench.flex -o "$dir/bench"
            "$dir/bench" "$dir" --save
            ;;
        *)
            echo "usage: $0 [--path] [--bench]" >&2
            exit 2
            ;;
    esac
done
