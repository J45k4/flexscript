#!/bin/bash
# Usage: build.sh [output-directory] [target ...]
# A film, a game or a standalone scene need only their own programs and kernels.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=${1:-build/orbit}
if (( $# )); then shift; fi
if (( !$# )) || [[ "$*" == all ]]; then
    set -- minimal orbit game director remote export layers breach pack-impact grade score titles flight-score tidekeeper tide-bake tide-score tide-export farm
fi
declare -A programs=()
render=0
gas=0
for target in "$@"; do
    case "$target" in
        kernels) render=1; continue ;;
        orbit) source=orbit/main; render=1; gas=1 ;;
        game|director|remote|export) source=orbit/$target; render=1; gas=1 ;;
        layers) source=orbit/layers; gas=1 ;;
        minimal|breach) source=orbit/$target; render=1 ;;
        grade|score|titles|flight-score|pack-impact) source=orbit/$target ;;
        tidekeeper) source=tide/main; render=1 ;;
        tide-bake|tide-score|tide-export) source=tide/${target#tide-} ;;
        farm) source=farm/main ;;
        *) echo "Unknown Orbit build target: $target" >&2; exit 2 ;;
    esac
    programs[$target]=examples/$source.flex
done
mkdir -p "$dir"
out=$(mktemp -d "$dir/compile.XXXXXXXX")
trap 'rm -rf -- "$out"' EXIT
if [[ -z "${FLEXSCRIPT:-}" ]]; then
    examples/orbit/compiler.sh "$out/flexscript"
    FLEXSCRIPT="$out/flexscript"
fi
export FLEXSCRIPT
if (( render )); then
    for pass in render/path render/raster render/learned; do
        bash "libs/$pass/build.sh" "$out"
    done
fi
if (( gas )); then bash libs/physics/fluids/build.sh "$out"; fi
if [[ -v programs[orbit] || -v programs[game] || -v programs[director] || -v programs[remote] ]]; then
    for pass in capture hdr10 vcn_nv12 vcn_p010 avc_strength avc_filter encode_input encode_motion encode_transform encode_pack; do
        "$FLEXSCRIPT" --target rdna-gfx1201 "libs/video/rdna/$pass.flex" -o "$out/$pass.hsaco"
    done
fi
if [[ -v programs[remote] ]]; then
    cp examples/orbit/remote.{html,css,js} "$out/"
fi
if [[ -v programs[layers] ]]; then
    "$FLEXSCRIPT" --target rdna-gfx1201 libs/render/path/dome-kernel.flex -o "$out/dome.hsaco"
    "$FLEXSCRIPT" --target rdna-gfx1201 libs/render/path/medium-kernel.flex -o "$out/medium.hsaco"
fi
for target in "${!programs[@]}"; do
    "$FLEXSCRIPT" "${programs[$target]}" -o "$out/$target"
done
mv -f -- "$out/"* "$dir/"
printf 'Built %s in %s\n' "$*" "$dir"
