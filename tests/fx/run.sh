#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
compiler=${FLEX_COMPILER:-build/flexscript-head}
export FLEX_RENDER_BACKEND=gl
python3 scripts/fx-shaders.py --check
"$compiler" libs/fx/particles-test.flex -o "$work/particles"
(cd "$work" && ./particles)
for test in geometry gpu game; do
    "$compiler" "tests/fx/$test.flex" -o "$work/$test"
    "$work/$test"
done
"$compiler" examples/fx-editor/main.flex -o "$work/editor"
FLEX_GUI_BACKEND=sdl2 SDL_VIDEODRIVER=dummy "$work/editor" "$work/trial.fxpa" --test
"$work/game" "$work/trial.fxpa"
"$compiler" examples/eclipse/main.flex -o "$work/eclipse"
(cd "$work" && ./eclipse --width 640 --height 360 --capture first.png)
"$work/eclipse" --width 640 --height 360 --time 900 --capture "$work/second.png"
test -s "$work/first.png"
test -s "$work/second.png"
if cmp -s "$work/first.png" "$work/second.png"; then
    echo "Expected animation" >&2
    exit 1
fi
echo "FX checks passed"
