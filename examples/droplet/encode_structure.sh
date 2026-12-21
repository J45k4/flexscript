#!/bin/bash
set -euo pipefail
exec "$(dirname "$0")/encode_rupture.sh" --structure
