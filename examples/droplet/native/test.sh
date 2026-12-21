#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
unset DISPLAY WAYLAND_DISPLAY
export FLEXSCRIPT=${FLEXSCRIPT:-build/flexscript-rt}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$FLEXSCRIPT" examples/droplet/native/structure-test.flex -o "$tmp/structure"
"$tmp/structure"
"$FLEXSCRIPT" scripts/test-rdna-ray.flex -o "$tmp/rays"
"$tmp/rays" --compiler "$FLEXSCRIPT"
for target in hip ptx; do
    if "$FLEXSCRIPT" --target "$target" scripts/test-rdna-ray-kernel.flex -o "$tmp/invalid" 2>"$tmp/errors"; then
        echo "Unexpected support for RDNA instructions on $target" >&2
        exit 1
    fi
    grep -q 'require rdna-gfx1201' "$tmp/errors"
done
libs/render/rdna_mesh/test.sh
film=build/native-film/film
for t in 0 24000 31500 41000 49100 85500 113000 115100 116450 117100; do
    "$film" --width 640 --height 268 --time "$t" --frames 1 > "$tmp/$t.rgba"
done
python3 - "$tmp" <<'PY'
from pathlib import Path
import sys
files = list(Path(sys.argv[1]).glob('*.rgba'))
frames = set()
for file in files:
    frame = file.read_bytes()
    assert len(frame) == 640*268*4 and min(frame[3::4]) == 255
    assert max(frame[0::4])-min(frame[0::4]) > 50
    frames.add(frame)
assert len(frames) == 10
print('Ten distinct headless frames passed')
PY
SDL_VIDEO_DRIVER=dummy "$film" --preview 1 --time 24000 --frames 2
# The Ignition edit has independent timing and uses the trailing camera.
python3 - <<'PY'
from subprocess import check_output
def frame(t):
    rgba = check_output(['build/native-film/ignition', '--width','640', '--height','268',
                         '--time',str(t), '--frames','1', '--samples','2'])
    assert len(rgba) == 640*268*4 and min(rgba[3::4]) == 255
    return rgba
shots = [frame(t) for t in (7500, 7700, 7916, 8000, 11000, 12500, 13950, 14000, 46600, 47000)]
assert len(set(shots)) == len(shots)
assert sum(shots[2][::4]) > 1.5 * sum(shots[1][::4]), 'missing release flash'
assert frame(75000) == frame(0), 'edit does not loop'
print('Ignition launch, approach, passage, impact, turn and loop passed')
PY
