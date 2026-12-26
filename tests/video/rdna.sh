#!/usr/bin/env bash
# Opt-in hardware suite. The native cases need the Flexscript compiler and
# the renderer's gfx1201 HSA session. FFmpeg only supplies optional fixtures.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
if [[ -z ${FLEXSCRIPT:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
export FLEXSCRIPT="$compiler"
kernels="$work/kernels"
examples/video/build.sh "$kernels"
for test in pictures mp4_encode rdna rdna_capture rdna_hdr10 rdna_encode rdna_export rdna_live rdna_coded rdna_avc rdna_avc_motion rdna_hevc rdna_hevc_motion rdna_hevc_transform rdna_scene; do
    "$compiler" "tests/video/$test.flex" -o "$work/$test"
done

if [[ ${VCN:-0} == 1 ]]; then
    "$compiler" tests/video/vcn.flex -o "$work/vcn"
    "$work/vcn" "$kernels" "$work" ${VCN_DEVICE:+"$VCN_DEVICE"}
    for profile in 0 1 2 3 4; do
        "$kernels/flexvideo-static" yuv "$work/vcn-$profile.mp4" > "$work/vcn.yuv"
        if [[ ${INTEROP:-1} == 1 ]]; then
            ffmpeg -v error -xerror -threads 1 -i "$work/vcn-$profile.mp4" -f rawvideo - | cmp - "$work/vcn.yuv"
        fi
    done
    "$kernels/flexvideo" encode --encoder vcn ${VCN_DEVICE:+--device "$VCN_DEVICE"} --codec high --width 322 \
        --height 182 --input yuv420p --async 2 --output "$work/vcn-cli.mp4" < "$work/vcn.yuv"
    "$kernels/flexvideo-static" info "$work/vcn-cli.mp4" | grep -Fx 'frames=53'
    "$kernels/flexvideo" encode --encoder vcn ${VCN_DEVICE:+--device "$VCN_DEVICE"} --codec av1 --width 322 \
        --height 182 --input yuv420p --async 2 --keyint 12 --output "$work/vcn-av1.ivf" < "$work/vcn.yuv"
    "$kernels/flexvideo-static" info "$work/vcn-av1.ivf" | grep -Fx 'frames=53'
    "$kernels/flexvideo-static" yuv "$work/vcn-av1.ivf" > "$work/vcn-ivf.yuv"
    if [[ ${INTEROP:-1} == 1 ]]; then
        ffmpeg -v error -xerror -threads 1 -i "$work/vcn-av1.ivf" -f rawvideo - | cmp - "$work/vcn-ivf.yuv"
    fi
fi

avc=()
hevc=()
if [[ ${INTEROP:-1} == 1 ]]; then
    # Crop into partial workgroups and include both closed and open GOPs.
    ff=(ffmpeg -v error -xerror -f lavfi -i testsrc2=size=406x242:rate=24:duration=1 -threads 1)
    avc=("$work/high.mp4" "$work/slices.mp4" "$work/baseline.mp4")
    "${ff[@]}" -c:v libx264 -profile:v high -vf fade=in:0:12 \
        -x264-params ref=5:direct=temporal:bframes=4:b-adapt=0:open-gop=1:keyint=12 "${avc[0]}"
    "${ff[@]}" -c:v libx264 -x264-params slice-max-mbs=73:repeat-headers=1:keyint=12 "${avc[1]}"
    "${ff[@]}" -c:v libx264 -profile:v baseline -x264-params cabac=0:keyint=12 "${avc[2]}"
    for fmt in yuv420p yuv420p10le; do
        movie="$work/$fmt.mp4"
        "${ff[@]}" -c:v libx265 -pix_fmt "$fmt" -tag:v hvc1 -colorspace bt709 \
            -x265-params pools=none:frame-threads=1:log-level=error:keyint=12:bframes=4:b-adapt=0 "$movie"
        hevc+=("$movie")
    done
    # x265 disables WPP with pools=none. Include independent arithmetic
    # substreams, both CTU sizes and a final partially visible CTU row.
    for ctu in 32 64; do
        movie="$work/wpp-$ctu.mp4"
        fmt=yuv420p
        if [[ $ctu == 64 ]]; then fmt=yuv420p10le; fi
        ffmpeg -v error -xerror -f lavfi -i testsrc2=size=786x412:rate=8:duration=1 \
            -threads 1 -c:v libx265 -pix_fmt "$fmt" -tag:v hvc1 \
            -x265-params "pools=2:frame-threads=1:log-level=error:wpp=1:ctu=$ctu:bframes=3:b-adapt=0" "$movie"
        hevc+=("$movie")
    done
    # Check every reference decoder frame before using it as the GPU oracle.
    for movie in "${avc[@]}" "${hevc[@]}"; do
        ffmpeg -v error -xerror -y -i "$movie" -f rawvideo "$work/ref.yuv"
        "$kernels/flexvideo" yuv "$movie" > "$work/actual.yuv"
        cmp "$work/ref.yuv" "$work/actual.yuv"
    done
fi
"$work/pictures" "$work/red-high.mp4" "$work/red-main10.mp4"
"$work/mp4_encode" "$work/native.mp4"
avc+=("$work/red-high.mp4" "$work/native.mp4")
hevc+=("$work/red-main10.mp4")
"$work/rdna_avc_motion" "$kernels"
"$work/rdna_capture" "$kernels"
"$work/rdna_hdr10" "$kernels"
"$work/rdna_encode" "$kernels" "$work/rdna-encode.mp4" "$work/rdna-encode.yuv"
"$work/rdna_export" "$kernels" "$work/device.mp4" "$work/queued.mp4"
"$kernels/flexvideo-static" yuv "$work/device.mp4" > "$work/driver.yuv"
"$kernels/flexvideo-static" encode --codec av1 --width 322 --height 182 --input yuv420p \
    --frames 6 --keyint 3 --fragment 2 --output "$work/native-av1.mp4" < "$work/driver.yuv"
"$kernels/flexvideo-static" decode "$work/native-av1.mp4" | "$kernels/flexvideo-static" encode \
    --codec hevc10 --width 322 --height 182 --keyint 3 --output "$work/native-hdr10.mp4"
if [[ ${VCN:-0} == 1 ]]; then
    av1=("$work/vcn-4.mp4" "$work/vcn-av1.ivf" "$work/native-av1.mp4")
    if [[ ${INTEROP:-1} == 1 ]] && ffmpeg -hide_banner -encoders 2>/dev/null | grep -w libaom-av1 >/dev/null; then
        # Hidden references, multiple tiles and show_existing_frame.
        ffmpeg -v error -xerror -f lavfi -i testsrc2=size=352x288:rate=24 -frames:v 32 \
            -c:v libaom-av1 -cpu-used 6 -threads 2 -g 16 -tiles 2x2 -lag-in-frames 16 \
            -aq-mode 1 "$work/lookahead.mp4"
        av1+=("$work/lookahead.mp4")
    fi
    "$work/rdna" "$kernels" "$work/vcn.mov" --vcn "${av1[@]}"
    "$work/rdna_coded" "$kernels" --vcn "${av1[@]}"
    "$kernels/bench" "$kernels" "$work/vcn-4.mp4" --vcn
    # Decode, sample on the mesh and capture the rendered viewport.
    # Compare identical encoders with two independent picture sources.
    for encoder in cpu rdna vcn; do
        for decoder in cpu vcn; do
            "$kernels/screen" "$kernels" "$work/vcn-4.mp4" "$work/$decoder-screen.mp4" 3 4 \
                --decoder "$decoder" --encoder "$encoder"
        done
        cmp "$work/vcn-screen.mp4" "$work/cpu-screen.mp4"
        "$kernels/flexvideo-static" yuv "$work/vcn-screen.mp4" > "$work/screen.yuv"
        test "$(wc -c < "$work/screen.yuv")" -eq $((960 * 540 * 3 / 2 * 4))
        if [[ ${INTEROP:-1} == 1 ]]; then
            ffmpeg -v error -xerror -threads 1 -i "$work/vcn-screen.mp4" -f rawvideo - | cmp - "$work/screen.yuv"
        fi
    done
    if "$kernels/screen" "$kernels" "$work/vcn-0.mp4" "$work/vcn-screen.mp4" 0 1 --decoder vcn 2>/dev/null; then exit 1; fi
    cmp "$work/vcn-screen.mp4" "$work/cpu-screen.mp4"
    stream="$work/live-av1.mp4"
    "$work/rdna_live" make "$stream" av1
    "$work/rdna_live" early "$kernels" < "$stream"
    for linear in 0 1; do
        cat "$stream" | "$work/rdna_live" "$kernels" "$stream" "$linear" 3
    done
    cat "$stream" | "$kernels/screen" "$kernels" - "$work/pipe.mp4" 0 23 --decoder vcn --encoder vcn
    "$kernels/screen" "$kernels" "$stream" "$work/file.mp4" 0 23 --decoder cpu --encoder vcn
    cmp "$work/pipe.mp4" "$work/file.mp4"
fi
opts=(encode --width 322 --height 182 --input yuv420p --fps 60 --async 2)
"$kernels/flexvideo" "${opts[@]}" --encoder rdna --kernels "$kernels" --output "$work/driver.mp4" < "$work/driver.yuv"
"$kernels/flexvideo" "${opts[@]}" --rdna "$kernels" --output "$work/legacy.mp4" < "$work/driver.yuv"
cmp "$work/driver.mp4" "$work/legacy.mp4"
for codec in h264 high hevc; do
    stream="$work/live-$codec.mp4"
    "$work/rdna_live" make "$stream" "$codec"
    cat "$stream" | "$work/rdna_live" "$kernels" "$stream" 0 1
    cat "$stream" | "$work/rdna_live" "$kernels" "$stream" 1 2
    cat "$stream" | "$work/rdna_live" "$kernels" "$stream" 0 0
done
# The material must sample the same frames across fMP4 boundaries,
# including a future reference decoded before the B pictures.
"$kernels/screen" "$kernels" "$work/live-high.mp4" "$work/from-file.mp4" 0 23
cat "$work/live-high.mp4" | "$kernels/screen" "$kernels" - "$work/from-pipe.mp4" 0 23
cmp "$work/from-file.mp4" "$work/from-pipe.mp4"
# Reusing a short fixture exercises the benchmark's duration and rate
# calculation without timing assertions on shared or power-limited GPUs.
"$kernels/bench-encode" "$kernels" "$work/device.mp4" 7 26 10 paced "$work/paced.mp4" \
    1800000 --repeat 3 --slots 2 > "$work/benchmark.log"
grep -q 'total frames=21$' "$work/benchmark.log"
grep -q 'queue slots=2$' "$work/benchmark.log"
grep -Eq 'p99 us=[0-9]+' "$work/benchmark.log"
grep -Eq 'peak pending=[0-2] ' "$work/benchmark.log"
grep -q 'missed 60 Hz producer deadlines=' "$work/benchmark.log"
"$kernels/flexvideo-static" info "$work/paced.mp4" | grep -Fx 'frames=21'
"$kernels/bench-encode" "$kernels" "$work/device.mp4" 7 26 10 queued "$work/deep.mp4" \
    1800000 --slots 16 --repeat 3 > "$work/deep.log"
grep -q 'queue slots=16$' "$work/deep.log"
cmp "$work/paced.mp4" "$work/deep.mp4"
for slots in 0 65; do
    if "$kernels/bench-encode" "$kernels" "$work/device.mp4" 7 26 10 queued \
        "$work/bad.mp4" --slots "$slots" 2>/dev/null; then exit 1; fi
done
if [[ ${INTEROP:-1} == 1 ]]; then
    rate=$(ffprobe -v error -select_streams v:0 -show_entries stream=bit_rate -of csv=p=0 "$work/paced.mp4")
    grep -Fq "video kb/s=$(((rate+500)/1000))  target kb/s=1800" "$work/benchmark.log"
    ffmpeg -v error -xerror -i "$work/rdna-encode.mp4" -pix_fmt yuv420p -f rawvideo - | cmp "$work/rdna-encode.yuv" -
    "$kernels/flexvideo-static" yuv "$work/queued.mp4" > "$work/queued.yuv"
    ffmpeg -v error -xerror -i "$work/queued.mp4" -map 0:v:0 -f rawvideo - | cmp "$work/queued.yuv" -
fi
avc+=("$work/rdna-encode.mp4" "$work/queued.mp4")
"$work/rdna_avc" "$kernels" "${avc[@]}"
"$work/rdna_hevc_transform" "$kernels"
"$work/rdna_hevc_motion" "$kernels"
"$work/rdna_hevc" "$kernels"
for movie in "${hevc[@]}"; do
    "$work/rdna_hevc_motion" "$kernels" "$movie"
    "$work/rdna_hevc" "$kernels" "$movie"
done
# Exercise cleanup and CPU fallback after loading all but the transform modules.
mkdir "$work/partial"
cp "$kernels"/{texture,avc_filter,avc_strength,avc_mc,hevc_deblock,hevc_sao,hevc_mc}.hsaco "$work/partial"
"$work/rdna_coded" "$kernels" "${avc[@]}" "${hevc[@]}" "$@"
"$work/rdna" "$kernels" "$work/odd.mov" --partial "$work/partial" "${avc[@]}" "${hevc[@]}" \
    "$work/native-av1.mp4" "$work/native-hdr10.mp4" "$@"
"$work/rdna_scene" "$kernels" "$kernels" "$work/screen.mov"
"$kernels/screen" "$kernels" "${avc[0]}" "$work/clip.mov" 0 3
"$kernels/flexvideo" decode "$work/clip.mov" > "$work/clip.rgba"
test "$(wc -c < "$work/clip.rgba")" -eq $((960 * 540 * 4 * 3))
# Record directly to MP4 and feed the result back through the GPU decoder.
"$kernels/screen" "$kernels" "${avc[0]}" "$work/clip.mp4" 0 3
# Omit capture.hsaco to force the CPU colour conversion path. The resulting
# container, sample index and encoded pictures must be exactly the same.
mkdir "$work/no-capture"
for kernel in "$kernels"/*.hsaco; do
    if [[ ${kernel##*/} != capture.hsaco ]]; then ln -s "$kernel" "$work/no-capture/"; fi
done
"$kernels/screen" "$work/no-capture" "${avc[0]}" "$work/clip-cpu.mp4" 0 3
cmp "$work/clip.mp4" "$work/clip-cpu.mp4"
"$kernels/flexvideo" yuv "$work/clip.mp4" > "$work/clip.yuv"
test "$(wc -c < "$work/clip.yuv")" -eq $((960 * 540 * 3 / 2 * 3))
"$work/rdna_coded" "$kernels" "$work/clip.mp4"
if [[ ${INTEROP:-1} == 1 ]]; then
    ffmpeg -v error -xerror -i "$work/clip.mp4" -f rawvideo - | cmp "$work/clip.yuv" -
fi
echo "Native RDNA video and renderer checks passed"
