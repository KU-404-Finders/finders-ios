#!/bin/bash
set -euo pipefail
IOS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/finders-ios-contracts.XXXXXX")"
trap 'rm -rf "$TEST_TMP"' EXIT
FIXTURE_BUNDLE="$TEST_TMP/CampusFixtures.bundle"
mkdir -p "$FIXTURE_BUNDLE/Contents/Resources/Campus"
cp "$IOS_ROOT"/Finders/Resources/Campus/*.json "$FIXTURE_BUNDLE/Contents/Resources/Campus/"
cat > "$FIXTURE_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>kr.ac.konkuk.finders.campus-tests</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST
xcrun swiftc -swift-version 5 \
  -module-cache-path "${TMPDIR:-/tmp}/finders-ios-swift-module-cache" \
  "$IOS_ROOT"/Finders/Models/*.swift \
  "$IOS_ROOT"/Finders/Services/*.swift \
  "$IOS_ROOT"/Finders/Campus/CampusStore.swift \
  "$IOS_ROOT"/Tests/ContractTests.swift \
  -o "$TEST_TMP/contracts"
"$TEST_TMP/contracts" "$FIXTURE_BUNDLE"
