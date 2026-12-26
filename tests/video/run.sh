#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ -z ${FLEXSCRIPT:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
"$compiler" tests/video/codec.flex -o "$tmp/codec"
"$tmp/codec" "$tmp/check.mov"
for case_name in mp4_write mp4_encode; do
    "$compiler" "tests/video/$case_name.flex" -o "$tmp/$case_name"
    "$tmp/$case_name" "$tmp/$case_name.mp4"
done
for case_name in mp4 avc avc_predict avc_write avc_search avc_encode hevc hevc_cabac hevc_residual hevc_inter hevc_filter aac pictures; do
    "$compiler" "tests/video/$case_name.flex" -o "$tmp/$case_name"
    "$tmp/$case_name"
done
"$compiler" scripts/flexvideo.flex -o "$tmp/flexvideo"
echo "Native AVC, HEVC, AAC, MOV and MP4 tests passed"
if [[ ${INTEROP:-1} == 1 ]]; then
    python3 tests/video/interop.py "$tmp/flexvideo" "$tmp/test.mov"
    python3 tests/video/encode.py "$tmp"
    python3 tests/video/mp4.py "$tmp"
    python3 tests/video/avc.py "$tmp/avc"
    python3 tests/video/audio.py "$tmp"
    python3 tests/video/aac.py "$tmp"
    python3 tests/video/h265.py "$tmp"
fi
if [[ ${RDNA:-0} == 1 ]]; then tests/video/rdna.sh; fi
