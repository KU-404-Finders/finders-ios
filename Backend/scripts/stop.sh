#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Keep the iOS database and uploaded photos for the next launch.
docker compose -f compose.yml stop
