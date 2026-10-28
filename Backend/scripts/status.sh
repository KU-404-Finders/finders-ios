#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose -f compose.yml ps
curl --fail --silent --show-error "http://localhost:${FINDERS_IOS_PORT:-18081}/actuator/health"
printf '\n'
docker compose -f compose.yml exec -T ai python -c 'import urllib.request; print(urllib.request.urlopen("http://127.0.0.1:8000/health/ready").read().decode())'
