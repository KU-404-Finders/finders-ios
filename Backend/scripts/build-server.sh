#!/bin/bash
# Optional rebuild: even Gradle outputs stay inside finders-ios/Backend.
set -euo pipefail
BACKEND_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SERVER_DIR="${FINDERS_SERVER_SOURCE:-$BACKEND_DIR/../../finders-server-api}"
SNAPSHOT_DIR="$BACKEND_DIR/.runtime/server-source"
mkdir -p "$SNAPSHOT_DIR"
rsync -a --delete --exclude='.git' --exclude='.gradle' --exclude='build' \
  --exclude='local-match' --exclude='uploads' --exclude='ai-service' --exclude='.env' \
  --exclude='.env.*' --exclude='logs' "$SERVER_DIR/" "$SNAPSHOT_DIR/"
cd "$SNAPSHOT_DIR"
if [[ -z "${JAVA_HOME:-}" && -x /usr/libexec/java_home ]]; then
  export JAVA_HOME="$(/usr/libexec/java_home -v 21)"
fi
export GRADLE_USER_HOME="${FINDERS_IOS_GRADLE_HOME:-$BACKEND_DIR/.runtime/gradle-home}"
./gradlew --no-daemon :finder-app:bootJar
cp finder-app/build/libs/finder-app-0.0.1-SNAPSHOT.jar "$BACKEND_DIR/.runtime/server.jar.pending"
mv "$BACKEND_DIR/.runtime/server.jar.pending" "$BACKEND_DIR/.runtime/server.jar"
shasum -a 256 "$BACKEND_DIR/.runtime/server.jar" > "$BACKEND_DIR/.runtime/server-source.sha256"
printf 'iOS 전용 서버 빌드 완료: %s\n' "$BACKEND_DIR/.runtime/server.jar"
