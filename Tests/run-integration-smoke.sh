#!/bin/bash
set -euo pipefail
IOS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/finders-ios-integration.XXXXXX")"
trap 'rm -rf "$TEST_TMP"' EXIT
xcrun swiftc -swift-version 5 \
  -module-cache-path "${TMPDIR:-/tmp}/finders-ios-swift-module-cache" \
  "$IOS_ROOT"/Finders/Models/*.swift \
  "$IOS_ROOT"/Finders/Services/*.swift \
  "$IOS_ROOT"/Tests/IntegrationSmoke.swift \
  -o "$TEST_TMP/integration"
"$TEST_TMP/integration" "$IOS_ROOT/../experiments/Image Test/airpot_1.JPG"
