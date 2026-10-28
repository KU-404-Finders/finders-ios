#!/bin/bash
set -euo pipefail
BACKEND_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SERVER_DIR="${FINDERS_SERVER_SOURCE:-$BACKEND_DIR/../../finders-server-api}"
JAR="${FINDERS_SERVER_JAR:-$SERVER_DIR/finder-app/build/libs/finder-app-0.0.1-SNAPSHOT.jar}"
if [[ ! -f "$JAR" ]]; then
  printf '서버 JAR가 없습니다: %s\n먼저 Backend/scripts/build-server.sh를 실행하세요.\n' "$JAR" >&2
  exit 1
fi
mkdir -p "$BACKEND_DIR/.runtime"
cp "$JAR" "$BACKEND_DIR/.runtime/server.jar.pending"
mv "$BACKEND_DIR/.runtime/server.jar.pending" "$BACKEND_DIR/.runtime/server.jar"
shasum -a 256 "$JAR" > "$BACKEND_DIR/.runtime/server-source.sha256"
printf '기존 서버 JAR를 iOS 전용 디렉터리로 복사했습니다: %s\n' "$JAR"
