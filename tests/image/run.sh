#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
compiler=${FLEXSCRIPT:-${FLEX_COMPILER:-build/orbit/flexscript}}
if [[ -z ${FLEXSCRIPT:-}${FLEX_COMPILER:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
compiler=$(realpath "$(command -v "$compiler")")
export FLEX_COMPILER="$compiler" FLEXSCRIPT="$compiler" FLEXSCRIPT_LIB="$PWD/libs"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pipelines=(ir direct)
if [[ -n ${PIPELINE:-} ]]; then pipelines=("$PIPELINE"); fi
large=()
limits=()
maxsize=()
if [[ ${LARGE:-0} == 1 ]]; then
    large=(--large)
    limits=(--limits --exhaustive)
    maxsize=(--max-size)
fi

for pipeline in "${pipelines[@]}"; do
    echo "Testing native images ($pipeline)"
    build=("$compiler" --native-pipeline "$pipeline")
    dir="$tmp/$pipeline"
    mkdir "$dir"
    mkfifo "$dir/pipe.png"
    ln -s a.PnG "$dir/link.png"
    truncate -s 67108865 "$dir/too-large.png"
    for test in filters edges features segment segment-photo motion restore integration video; do
        "${build[@]}" "tests/image/$test.flex" -o "$dir/$test"
        case "$test" in
            integration|video) "$dir/$test" "$dir" ;;
            segment) "$dir/$test" "${maxsize[@]}" ;;
            *) "$dir/$test" ;;
        esac
    done
    "${build[@]}" scripts/train-image-restore.flex -o "$dir/train"
    "$dir/train" | cmp - libs/image/restore-weights.flex
    echo "PASS reproducible model training"
    "${build[@]}" scripts/fleximage.flex -o "$dir/fleximage"
    "${build[@]}" examples/image/inspect.flex -o "$dir/inspect"
    "${build[@]}" examples/image/enhance.flex -o "$dir/enhance"
    if command -v readelf >/dev/null; then
        if readelf -l "$dir/fleximage" "$dir/inspect" "$dir/enhance" | grep -E 'INTERP|DYNAMIC'; then
            echo 'Unexpected dynamic link in CPU executable' >&2
            exit 1
        fi
    fi
    PATH='' "$dir/fleximage" tests/image/restore-data/chelsea.png "$dir/eye.webp" --cutout 22 19 89 79
    PATH='' "$dir/fleximage" "$dir/eye.webp" "$dir/eye.png" --denoise 18 --super --sharpen 40
    PATH='' "$dir/fleximage" info "$dir/eye.png" | grep -q '"width":256,"height":256,"alpha":1'
    PATH='' "$dir/enhance" "$dir/source.mp4" "$dir/cli.mp4" 2 4 25
    PATH='' "$dir/inspect" "$dir/source.mp4" 1 "$dir/pair" 2
    for frame in first middle next features edges flow; do
        PATH='' "$dir/fleximage" info "$dir/pair/$frame.png" | grep -q '"width":130,"height":74'
    done
    PATH='' "$dir/fleximage" "$dir/pair/first.png" "$dir/mid.png" --interpolate "$dir/pair/next.png" 32768
    cmp "$dir/mid.png" "$dir/pair/middle.png"
    echo "PASS standalone image and video commands"
    if [[ ${LARGE:-0} == 1 ]]; then
        "${build[@]}" tests/image/motion-limits.flex -o "$dir/motion-limits"
        "$dir/motion-limits"
        (ulimit -v 65536 && "$dir/motion-limits" pressure)
        echo "PASS motion limits and low-memory recovery"
    fi
    if [[ ${INTEROP:-0} == 1 ]]; then
        python3 scripts/test-image.py --pipeline "$pipeline"
        python3 tests/image/edges.py --pipeline "$pipeline" "${limits[@]}"
        python3 tests/image/interop.py "$dir"
    fi
done
if [[ ${INTEROP:-0} == 1 ]]; then
    for test in png webp vp8enc filters; do
        python3 "tests/image/$test.py" --pipeline "${PIPELINE:-both}" "${large[@]}"
    done
    for test in jpeg vp8dec; do
        python3 "tests/image/$test.py" --pipeline "${PIPELINE:-both}"
    done
fi
if [[ ${RDNA:-0} == 1 ]]; then
    libs/image/rdna/build.sh "$tmp/rdna"
    libs/video/rdna/build.sh "$tmp/rdna"
    for pipeline in "${pipelines[@]}"; do
        build=("$compiler" --native-pipeline "$pipeline")
        dir="$tmp/$pipeline"
        "${build[@]}" tests/image/rdna.flex -o "$dir/rdna"
        "$dir/rdna" "$tmp/rdna"
        "${build[@]}" scripts/fleximage-rdna.flex -o "$dir/fleximage-rdna"
        gpu=("$dir/fleximage-rdna" "$tmp/rdna")
        "${gpu[@]}" "$dir/eye.webp" "$dir/gpu.png" --denoise 18 --super --sharpen 40
        cmp "$dir/gpu.png" "$dir/eye.png"
        chain=(--mask "$dir/eye.webp" --resize 101 77 --orient 6 --fit 87 --orient 3
               --convolve 3 1 0 0 -1 0 -1 5 -1 0 -1 0 --unsharp 2 96 5 --bilateral 2 3 20
               --gaussian 2 --box 1 --median 1 --equalize --grayscale --adaptive 4 -3
               --erode 1 --dilate 1 --close 1 --open 1 --sobel --canny 20 60 --otsu
               --threshold 128 --quality 82)
        "$dir/fleximage" "$dir/eye.webp" "$dir/filters.webp" "${chain[@]}"
        "${gpu[@]}" "$dir/eye.webp" "$dir/gpu.webp" "${chain[@]}"
        if "${gpu[@]}" "$dir/eye.webp" "$dir/gpu.webp" --resize 0 5 2>"$dir/bad-size.log"; then
            echo 'Invalid texture size was accepted' >&2
            exit 1
        fi
        grep -q 'failed RDNA operation' "$dir/bad-size.log"
        cmp "$dir/filters.webp" "$dir/gpu.webp"
        echo "PASS native RDNA still image commands match CPU output"
        "${build[@]}" examples/image/texture.flex -o "$dir/texture"
        "$dir/texture" "$tmp/rdna" "$dir/source.mp4" "$dir/gpu.mp4" 12 32 2
        "$dir/texture" "$tmp/rdna" "$dir/source.mp4" "$dir/smooth.mp4" 12 32 2 2
        if "$dir/texture" "$tmp/rdna" "$dir/source.mp4" "$dir/smooth.mp4" 12 32 2 2 1 201 2>"$dir/bad-crop.log"; then
            echo 'Invalid crop was accepted' >&2
            exit 1
        fi
        grep -q 'crop 0..200' "$dir/bad-crop.log"
        "$dir/video" "$dir" "$dir/gpu.mp4" "$dir/smooth.mp4"
    done
fi
echo "Native image tests passed"
