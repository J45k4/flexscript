#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
dir=${1:-build/video/rdna}
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ -z ${FLEXSCRIPT:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
mkdir -p "$dir"
for pass in texture capture hdr10 vcn_nv12 vcn_p010 avc_transform avc_mc avc_strength avc_filter hevc_transform hevc_mc hevc_deblock hevc_sao \
            encode_input encode_motion encode_transform encode_pack; do
    "$compiler" --target rdna-gfx1201 "libs/video/rdna/$pass.flex" -o "$dir/$pass.hsaco"
done
