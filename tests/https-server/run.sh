#!/usr/bin/env bash
# Focus on the server executables. The shared proof aggregate checks
# both directions because the record and certificate code is shared.
set -euo pipefail
cd "$(dirname "$0")/../.."
export HTTPS_SERVER_ONLY=1
exec bash tests/https/run.sh
