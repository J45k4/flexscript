#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ -z ${FLEXSCRIPT:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
"$compiler" tests/video/codec.flex -o "$tmp/codec"
"$tmp/codec" "$tmp/check.mov"
for case_name in mp4_write mp4_encode mux export encoder av1_hdr_export replay fragments_read async; do
    "$compiler" "tests/video/$case_name.flex" -o "$tmp/$case_name"
    "$tmp/$case_name" "$tmp/$case_name.mp4"
done
for case_name in mp4 avc avc_predict avc_write avc_search avc_encode avc_high hevc hevc_cabac hevc_residual hevc_inter hevc_filter hevc_encode hevc10 hdr10 av1_encode av1_decode vcn_av1 aac aac_encode pictures; do
    "$compiler" "tests/video/$case_name.flex" -o "$tmp/$case_name"
    "$tmp/$case_name"
done
"$compiler" scripts/flexvideo.flex -o "$tmp/flexvideo"
"$compiler" scripts/flexvideo-static.flex -o "$tmp/flexvideo-static"
# Run the film finisher's standalone binary against the timed fixture.
for cmd in yuv pcm; do
    "$tmp/flexvideo" "$cmd" "$tmp/export.mp4" > "$tmp/reference.$cmd"
    "$tmp/flexvideo-static" "$cmd" "$tmp/export.mp4" | cmp - "$tmp/reference.$cmd"
    "$tmp/flexvideo-static" live "$cmd" < "$tmp/export.mp4" | cmp - "$tmp/reference.$cmd"
done
echo "Native AVC, HEVC, AV1, AAC, MOV and MP4 tests passed"
if [[ ${INTEROP:-1} == 1 ]]; then
    python3 tests/video/interop.py "$tmp/flexvideo" "$tmp/test.mov"
    python3 tests/video/encode.py "$tmp"
    python3 tests/video/mp4.py "$tmp"
    python3 tests/video/avc.py "$tmp/avc"
    python3 tests/video/audio.py "$tmp"
    python3 tests/video/aac.py "$tmp"
    python3 tests/video/h265.py "$tmp"
    python3 tests/video/avc_high.py "$tmp/avc_high"
    python3 tests/video/hevc_encode.py "$tmp"
    python3 tests/video/hevc10.py "$tmp"
    python3 tests/video/av1_encode.py "$tmp"
    python3 tests/video/av1_decode.py "$tmp"
    python3 tests/video/av1_hdr_export.py "$tmp"
    python3 tests/video/aac_encode.py "$tmp"
    python3 tests/video/fragments_read.py "$tmp"
    python3 tests/video/export.py "$tmp"
fi
if [[ ${NETWORK:-0} == 1 ]]; then
    python3 tests/video/stream.py "$tmp" --network
elif [[ ${INTEROP:-1} == 1 ]]; then
    python3 tests/video/stream.py "$tmp"
fi
if [[ ${RDNA:-0} == 1 ]]; then tests/video/rdna.sh; fi
