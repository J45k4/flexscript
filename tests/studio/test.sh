#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p build/studio-test
"${FLEXSCRIPT:-build/flexscript-rt}" tests/studio/main.flex -o build/studio-test/studio
SDL_VIDEO_DRIVER=dummy SDL_VIDEODRIVER=dummy timeout 60s build/studio-test/studio --test
