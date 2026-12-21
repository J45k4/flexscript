#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"${FLEX_COMPILER:-build/flexscript-head}" examples/fx-editor/main.flex -o "$work/editor"
FLEX_GUI_BACKEND=sdl2 SDL_VIDEODRIVER=dummy "$work/editor" "$work/trial.fxpa" --test
test -s "$work/trial.fxpa"
echo "Particle editor smoke test passed"
