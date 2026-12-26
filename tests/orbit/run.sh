#!/bin/bash
# Default is the native end-to-end pass. Set INTEROP=1 for Python OpenEXR,
# BLENDER=1 for independent asset decoders and FULL=1 for all library suites.
# NETWORK=1 exercises remote play over loopback. Optionally set CHROMIUM
# to a browser executable and REMOTE_ENCODER to cpu, rdna (default) or vcn.
# VCN=1 checks device-resident HDR10 against a host-input VCN recording.
set -euo pipefail
cd "$(dirname "$0")/../.."
b=build/orbit
if [[ ${SKIP_BUILD:-0} != 1 ]]; then examples/orbit/build.sh "$b"; fi
export FLEXSCRIPT=${FLEXSCRIPT:-$b/flexscript}
export FLEX_COMPILER="$FLEXSCRIPT"
d=$(mktemp -d "$b/check.XXXXXXXX")
trap 'rm -rf -- "$d"' EXIT
app=$b/orbit
grade=$b/grade
tests/orbit/headless.sh
for test in scene shot take flight-camera trace materials optics caustics room asset impact bridge tide rail variance spectrum medium overlay; do
    echo "Orbit test $test"
    "$FLEXSCRIPT" "tests/orbit/$test.flex" -o "$d/$test"
    case "$test" in
        asset) "$d/asset" tests/assets/fixtures/layers.gltf ;;
        shot) "$d/shot" --reference "$d/reference.bin" --trial "$d/trial.bin" --reverse "$d/reverse.cine" ;;
        materials) "$d/materials" --glb "$d/glass.glb" ;;
        impact) "$d/impact" --grid 32 --capture "$d/impact.png" ;;
        caustics) "$d/caustics" --output "$d/" ;;
        tide) "$d/tide" --glb "$d/lathe.glb" ;;
        *) "$d/$test" ;;
    esac
done
# A retimed motion export needs neither installed kernels nor a window.
motion=("$b/export" --kernels "$d/missing/" --usda "$d/Model.usda" --frames 2 --fps 24)
"${motion[@]}" --time 0 --edit "$d/reverse.cine" --shot-usda "$d/Reverse.usda" --abc "$d/reverse.abc"
"${motion[@]}" --time 0 --shot-usda "$d/Forward.usda" --abc "$d/forward.abc"
! cmp -s "$d/Forward.usda" "$d/Reverse.usda" || exit 1
! cmp -s "$d/forward.abc" "$d/reverse.abc" || exit 1
cp "$d/reverse.abc" "$d/keep.abc"
if "${motion[@]}" --time 22000 --abc "$d/reverse.abc" 2>/dev/null; then exit 1; fi
cmp "$d/keep.abc" "$d/reverse.abc"
if "${motion[@]}" --shot-usda "$d/Model.usda" 2>/dev/null; then exit 1; fi
models=()
if [[ ${BLENDER:-0} == 1 ]]; then models=(--clock-glb "$d/Tidekeeper.glb" --water-glb "$d/Water.glb"); fi
"$b/tidekeeper" --width 346 --height 201 --samples 3 --depth 5 --time 416 --cell 19 --photons 8192 --variance "${models[@]}" \
    --capture "$d/tide.png" --exr "$d/tide.exr" --glb "$d/Meridian.glb"
for name in Meridian Water Silk; do
    "$grade" --input "$d/tide.exr" --name "$name" --pass matte --capture "$d/$name.png"
done
tests/orbit/motion.sh "$d"
# Same recording, same instant, both physical presentation modes.
flight="$d/take.fxrp"
"$FLEXSCRIPT" scripts/flexvideo-static.flex -o "$d/finish"
vcn=(--encoder vcn)
if [[ ${VCN:-0} == 1 ]]; then
    "$FLEXSCRIPT" scripts/flexvideo.flex -o "$d/hardware"
    if [[ -n ${VCN_DEVICE:-} ]]; then vcn+=(--device "$VCN_DEVICE"); fi
fi
"$b/game" --replay --ticks 120 --record "$flight" --capture "$d/end.png"
"$b/game" --playback "$flight" --ticks 36 --capture "$d/replayed.png"
cmp "$d/end.png" "$d/replayed.png"
settings=(--width 592 --height 306 --samples 5 --depth 2)
for mode in raster path; do
    game=()
    film=()
    if [[ $mode == raster ]]; then film=(--raster); else game=(--path); fi
    "$b/game" --replay --ticks 120 --frames 1 --clean "${game[@]}" "${settings[@]}" --capture "$d/game.png"
    "$app" --flight "$flight" --time 1000 "${film[@]}" "${settings[@]}" --capture "$d/film.png"
    cmp "$d/game.png" "$d/film.png"
    # A recoverable linear negative must preserve exactly the same samples
    # as a direct, device-converted HDR10 master, before any title fades.
    linear=(--flight "$flight" --start 23 --frames 3 --fps 24 "${film[@]}" "${settings[@]}")
    "$app" "${linear[@]}" --codec hevc10 --capture "$d/live-hdr.mp4"
    "$app" "${linear[@]}" --raw-scene |
        "$d/finish" encode --width 592 --height 306 --frames 3 --codec hevc10 --qp 19 \
            --input scene-rgba64le --output "$d/recovered-hdr.mp4"
    cmp "$d/live-hdr.mp4" "$d/recovered-hdr.mp4"
    if [[ ${VCN:-0} == 1 ]]; then
        "$app" "${linear[@]}" "${vcn[@]}" --codec hevc10 --async 2 --capture "$d/surface-hdr.mp4"
        "$app" "${linear[@]}" --raw-scene |
            "$d/hardware" encode "${vcn[@]}" --width 592 --height 306 --frames 3 --codec hevc10 --qp 19 \
                --input scene-rgba64le --output "$d/host-hdr.mp4"
        cmp "$d/surface-hdr.mp4" "$d/host-hdr.mp4"
    fi
done
for rig in wing orbit; do
    "$app" --flight "$flight" --time 1450 --rig "$rig" --shutter 180 "${settings[@]}" --capture "$d/$rig.png"
done
! cmp -s "$d/wing.png" "$d/orbit.png" || exit 1
export SDL_VIDEO_DRIVER=dummy SDL_VIDEODRIVER=dummy
"$FLEXSCRIPT" tests/orbit/present.flex -o "$d/present"
"$d/present" dummy
# The operator can fly with instruments while a private GPU queue records
# the scene underneath. Verify both the clean movie and displayed HUD.
record=(--playback "$flight" --ticks 2 --width 592 --height 306 --frames 12 --async 3)
"$b/game" "${record[@]}" --rdna-encode --clean --capture "$d/camera.mp4"
record+=(--encoder rdna)
"$b/game" "${record[@]}" --window --capture-clean --capture "$d/window.mp4"
cmp "$d/camera.mp4" "$d/window.mp4"
"$b/game" "${record[@]}" --capture-clean --raw --capture "$d/preview.mp4" > "$d/hud.rgba"
cmp "$d/camera.mp4" "$d/preview.mp4"
"$b/game" "${record[@]}" --raw --capture "$d/instruments.mp4" | cmp - "$d/hud.rgba"
if cmp -s "$d/camera.mp4" "$d/instruments.mp4"; then exit 1; fi
# The engine and the first gate sound follow the same 168 simulation
# ticks across two picture rates, encoders and queue depths. AAC priming
# and trimming also have to survive an instant-replay snapshot.
sound=(--width 592 --height 306 --quality 0 --sound --clean --audio-bitrate 160000)
"$b/game" "${sound[@]}" --replay --ticks 7 --frames 24 --encoder rdna --async 3 \
    --capture "$d/sound.mp4" --keyint 4 --instant-replay "$d/last.mp4" --replay-frames 8
"$b/game" "${sound[@]}" --playback "$flight" --ticks 14 --frames 12 --codec av1 --async 0 \
    --capture "$d/voice.mp4"
"$d/finish" pcm "$d/sound.mp4" > "$d/flight.pcm"
[[ $(wc -c < "$d/flight.pcm") == $((168*400*4)) ]]
if cmp -s -n $((168*400*4)) /dev/zero "$d/flight.pcm"; then exit 1; fi
"$d/finish" pcm "$d/voice.mp4" | cmp - "$d/flight.pcm"
"$d/finish" pcm "$d/last.mp4" > "$d/last.pcm"
tail -c $((8*7*400*4)) "$d/flight.pcm" | cmp - "$d/last.pcm"
if "$b/game" "${sound[@]}" --replay --audio missing.wav --capture "$d/sound.mp4" 2>"$d/mixed.err"; then exit 1; fi
grep -q 'cannot be combined' "$d/mixed.err"
"$d/finish" pcm "$d/sound.mp4" | cmp - "$d/flight.pcm"
echo "Live stereo AAC matched flight playback and replay across two recording rates."
# A 10-bit recording must leave the SDR display alone, including the HUD.
# Check both renderers, also comparing the output before and after queueing.
for mode in raster path; do
    hdr=(--playback "$flight" --ticks 2 --width 592 --height 306 --frames 3 --samples 2 --depth 1)
    if [[ $mode == path ]]; then hdr+=(--path); fi
    "$b/game" "${hdr[@]}" --raw > "$d/monitor.rgba"
    hdr+=(--codec hevc10)
    for driver in cpu vcn; do
        if [[ $driver == vcn ]]; then
            if [[ ${VCN:-0} != 1 ]]; then continue; fi
            hdr+=("${vcn[@]}")
        fi
        "$b/game" "${hdr[@]}" --clean --async 0 --capture "$d/clean.mp4"
        "$b/game" "${hdr[@]}" --async 2 --capture-clean --raw --capture "$d/preview.mp4" | cmp - "$d/monitor.rgba"
        cmp "$d/clean.mp4" "$d/preview.mp4"
        "$b/game" "${hdr[@]}" --async 2 --raw --capture "$d/instruments.mp4" | cmp - "$d/monitor.rgba"
        if cmp -s "$d/clean.mp4" "$d/instruments.mp4"; then exit 1; fi
    done
done
tests/orbit/director.sh "$b"
if [[ ${NETWORK:-0} == 1 ]]; then
    remote=(--encoder "${REMOTE_ENCODER:-rdna}")
    if [[ -n ${CHROMIUM:-} ]]; then remote+=(--browser "$CHROMIUM" --course); fi
    python3 tests/orbit/remote.py "$b" "${remote[@]}"
    python3 tests/orbit/remote.py "$b" "${remote[@]}" --sound --fps 47
fi
if [[ ${WAYLAND_TEST:-0} == 1 ]]; then python3 tests/orbit/wayland.py "$d/present"; fi
# A saved timeline must reproduce the film and all of its linear passes.
shot=(--time 1700 --width 920 --height 574 --grid 48 --samples 3 --compress-exr)
"$app" "${shot[@]}" --shutter 165 --save-edit "$d/shot.cine" --capture "$d/cli.png" --exr "$d/cli.exr"
"$app" "${shot[@]}" --shutter 165 --edit "$d/shot.cine" --capture "$d/reload.png" --exr "$d/reload.exr"
cmp "$d/cli.png" "$d/reload.png"
cmp "$d/cli.exr" "$d/reload.exr"
"$app" "${shot[@]}" --shutter 0 --edit "$d/shot.cine" --capture "$d/sharp.png"
! cmp -s "$d/cli.png" "$d/sharp.png" || exit 1
"$grade" --input "$d/cli.exr" --name Peregrine --pass matte --capture "$d/ship.png"
if [[ ${OCIO_TEST:-0} == 1 ]]; then
    uv run --script scripts/ocio-bake.py "$d/aces.cube"
    "$grade" --input "$d/cli.exr" --display-lut "$d/aces.cube" --capture "$d/display.png"
    uv run --script tests/orbit/ocio.py "$d/cli.exr" "$d/display.png"
fi
# Compare the glTF clip with its bind pose at the same camera angle.
actor=(--asset tests/assets/fixtures/pose.gltf --time 570 --width 227 --height 116)
"$app" "${actor[@]}" --capture "$d/bind.png"
"$app" "${actor[@]}" --animation 0 --capture "$d/animated.png"
! cmp -s "$d/bind.png" "$d/animated.png" || exit 1
for key in day ap1; do
    args=()
    if [[ $key == ap1 ]]; then args=(--acescg --edit "$d/edit.cine"); else args=(--save-edit "$d/edit.cine"); fi
    "$app" "${args[@]}" --width 241 --height 101 --time 1680 --samples 8 --depth 2 --shutter 165 --denoise 0 \
        --exr "$d/$key.exr" --deep "$d/$key-deep.exr" --compress-exr --capture "$d/$key.png"
    if [[ ${INTEROP:-0} == 1 ]]; then python3 tests/orbit/deep.py "$d/$key.exr" "$d/$key-deep.exr" 8; fi
done
cmp "$d/day.png" "$d/ap1.png"
mv "$d/day-deep.exr" "$d/deep.exr"
for pass in beauty direct indirect albedo normal depth motion matte alpha; do
    "$grade" --input "$d/day.exr" --name Peregrine --pass "$pass" --capture "$d/$pass.png"
done
tint=(--red 6800 --green 1850 --blue 460)
"$grade" --input "$d/day.exr" --name Peregrine "${tint[@]}" --save-exr "$d/copper.exr"
"$grade" --input "$d/day.exr" --object 65536 "${tint[@]}" --save-exr "$d/by-number.exr"
cmp "$d/copper.exr" "$d/by-number.exr"
"$grade" --input "$d/deep.exr" --object 65536 "${tint[@]}" --save-deep "$d/copper-deep.exr" --save-exr "$d/resolved.exr"
if [[ ${INTEROP:-0} == 1 ]]; then python3 tests/orbit/grade.py "$d"; fi
tests/compositor/run.sh
tests/orbit/restart.sh
"$b/layers" --output "$d/stage" --grid 24 --sky-size 256 --quality 1 --time 5400 --frames 9
"$FLEXSCRIPT" tests/orbit/breach.flex -o "$d/breach-ref"
"$d/breach-ref" --input "$d/stage"
"$b/pack-impact" --input "$d/stage" --output "$d/packed" --grid 24
if "$b/pack-impact" --input "$d/stage" --output "$d/packed" --grid 24 2>/dev/null; then exit 1; fi
"$FLEXSCRIPT" tests/orbit/impact-pack.flex -o "$d/check-packed"
"$d/check-packed" --input "$d/stage" --packed "$d/packed" --grid 24
clip=("$b/breach" --input "$d/stage" --grid 24 --width 256 --height 144 --frame 5)
"${clip[@]}" --layer metal --raster --capture "$d/shell.png"
"${clip[@]}" --layer plume --samples 3 --capture "$d/fire.png" --exr "$d/fire.exr"
"${clip[@]}" --samples 3 --capture "$d/breach.png"
! cmp -s "$d/fire.png" "$d/breach.png" || exit 1
"${clip[@]}" --frames 4 --raw --raster > "$d/preview.rgba"
[[ $(stat -c %s "$d/preview.rgba") == $((4*256*144*4)) ]]
if "${clip[@]}" --frames 5 --raw --raster >/dev/null 2>&1; then exit 1; fi
# The 720th control tick is film picture 144. A resident cache in the
# game and a cold seek from the film must hit exactly the same samples.
event=(--impact "$d/stage" --impact-grid 24)
"$b/game" --playback "$flight" --ticks 180 --frames 4 --clean --preload-impact --impact "$d/packed" --impact-grid 24 \
    "${settings[@]}" --capture "$d/pinned.png"
"$app" --flight "$flight" --start 144 --fps 24 --raster "${event[@]}" "${settings[@]}" --capture "$d/stream.png"
cmp "$d/pinned.png" "$d/stream.png"
"$app" --flight "$flight" --time 6000 --raster "${event[@]}" "${settings[@]}" --capture "$d/seek.png"
cmp "$d/seek.png" "$d/stream.png"
"$app" --flight "$flight" --time 6000 --raster "${settings[@]}" --capture "$d/no-impact.png"
! cmp -s "$d/no-impact.png" "$d/pinned.png" || exit 1
"$b/game" --replay --record "$d/event.fxrp" --ticks 120 --clean "${event[@]}" "${settings[@]}"
cmp "$flight" "$d/event.fxrp"
"$b/flight-score" --flight "$flight" --output "$d/dry.wav" >"$d/dry.edit"
"$b/flight-score" --flight "$flight" --impact-cues --output "$d/event.wav" >"$d/event.edit" 2>"$d/event.log"
cmp "$d/dry.edit" "$d/event.edit"
grep -q 'Ignition at 5757 ms' "$d/event.log"
grep -q 'Module passage at 7626 ms' "$d/event.log"
[[ $(stat -c %s "$d/dry.wav") == "$(stat -c %s "$d/event.wav")" ]]
! cmp -s "$d/dry.wav" "$d/event.wav" || exit 1
if "$b/export" --flight "$flight" "${event[@]}" --abc "$d/ignored.abc" 2>/dev/null; then exit 1; fi
if "$app" "${event[@]}" --raster --capture "$d/ignored.png" 2>/dev/null; then exit 1; fi
if "$b/game" --replay --preload-impact --clean --frames 1 2>/dev/null; then exit 1; fi
if [[ ${BLENDER:-0} == 1 ]]; then
    "$b/export" --glb "$d/Peregrine.glb" --usda "$d/Peregrine.usda" --mtlx "$d/Peregrine.mtlx" \
        --shot-usda "$d/Periapsis.usda" --abc "$d/Peregrine.abc" --time 0 --frames 528 --edit "$d/edit.cine"
    "$b/export" --world --quality 2 --glb "$d/Periapsis.glb" --vdb "$d/Plume.vdb" --time 6400
    "$b/export" --flight "$flight" --usda "$d/Peregrine.usda" --shot-usda "$d/Flight.usda" --abc "$d/Flight.abc"
    blender --background --factory-startup --python-exit-code 1 --python tests/orbit/interop.py -- "$d"
    blender --background --factory-startup --python-exit-code 1 --python tests/orbit/shot.py -- "$d"
    blender --background --factory-startup --python-exit-code 1 --python tests/orbit/shot.py -- "$d" --flight
    "$FLEXSCRIPT" tests/orbit/layers.flex -o "$d/layers-ref"
    "$d/layers-ref" --output "$d/live.bin"
    blender --background --factory-startup --python-exit-code 1 --python tests/orbit/layers.py -- "$d/stage" "$d/live.bin"
    blender --background --factory-startup --python-exit-code 1 --python examples/orbit/blender.py -- "$d/stage"
    mv -T "$d/stage" "$d/relocated-stage"
    blender --background "$d/relocated-stage/Periapsis.blend" --python-exit-code 1 --python tests/orbit/assembly.py
fi
if [[ ${FULL:-0} == 1 ]]; then
    "$FLEXSCRIPT" --target rdna-gfx1201 tests/orbit/packed.flex -o "$d/packed.hsaco"
    "$FLEXSCRIPT" libs/render/rdna_mesh/test.flex -o "$d/mesh"
    python3 libs/render/rdna_mesh/reference.py --hardware >"$d/rays"
    "$d/mesh" "$d/rays" "$d/packed.hsaco" --hardware --packed
    for test in core playback audio; do
        "$FLEXSCRIPT" "tests/cinema/$test.flex" -o "$d/$test"
        "$d/$test"
    done
    tests/orbit/delivery.sh "$d"
    tests/orbit/replay.sh
    tests/assets/run.sh
    if [[ ${BLENDER:-0} == 1 ]]; then
        blender --background --factory-startup --python-exit-code 1 --python tests/assets/dcc.py -- build/asset-test
    fi
    tests/geometry/run.sh --examples
    tests/continuum/run.sh
    tests/particles/run.sh
    tests/farm/run.sh
    tests/fluids/run.sh
    tests/raster/run.sh --path
    tests/learned/test.sh
fi
echo 'Orbit integration passed.'
