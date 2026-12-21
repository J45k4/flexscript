#!/bin/bash
# One 5.2-second slow-motion shot. With BLUR=1 also bake both outer
# shutter samples. The centre layer alone works with Blender and Studio.
set -euo pipefail
cd "$(dirname "$0")/../.."
d=${1:-build/orbit/tide/motion}
app=${TIDE_BAKE:-build/orbit/tide-bake}
mkdir -p "$d"
exec 9>"$d/.bake.lock"
flock -n 9 || { echo "A bake already owns $d" >&2; exit 1; }
cell=${CELL:-10}
function bake_exposure {
    local output=$1 start=$2 layer pid failed=0
    local -a pids=()
    mkdir -p "$output"
    echo "Baking $output from $start ms"
    for layer in water grains silk; do
        (
            "$app" --layer "$layer" --output "$output/$layer.abc" --cell "$cell" \
                --start "$start" --step 4 --frames 125 --fps 24 >"$output/$layer.frames.part" 2>"$output/$layer.log"
            mv "$output/$layer.frames.part" "$output/$layer.frames"
        ) &
        pids+=("$!")
    done
    for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
    if (( failed )); then tail "$output/"*.log >&2; exit 1; fi
    tail -n 1 "$output/"*.frames
}
if [[ ${OUTER_ONLY:-0} != 1 ]]; then bake_exposure "$d" 2; fi
if [[ ${BLUR:-0} == 1 || ${OUTER_ONLY:-0} == 1 ]]; then
    bake_exposure "$d/open" 1
    bake_exposure "$d/close" 3
fi
