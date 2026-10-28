#!/bin/bash
set -euo pipefail
BACKEND_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$BACKEND_DIR"
if [[ ! -f .runtime/server.jar ]]; then
  ./scripts/prepare-server.sh
fi
docker compose -f compose.yml up -d --wait --wait-timeout 300
python3 scripts/seed.py
./scripts/status.sh
