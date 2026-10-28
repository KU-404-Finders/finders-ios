#!/bin/bash
set -euo pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'HELP'
Usage: bash Scripts/run-simulator.sh [SIMULATOR_UDID]

Build, install, and launch Finders with Xcode's default simulator signing.
Without a UDID, exactly one available iOS simulator must be booted.
An explicitly selected simulator is booted if necessary.
This script does not require or open Simulator.app.
HELP
  exit 0
fi
if [[ $# -gt 1 ]]; then
  printf 'Usage: bash Scripts/run-simulator.sh [SIMULATOR_UDID]\n' >&2
  exit 2
fi

cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

simulator_selection="$(xcrun simctl list devices available --json | python3 -c '
import json
import sys

requested = sys.argv[1]
devices = [
    device
    for runtime, entries in json.load(sys.stdin)["devices"].items()
    if ".iOS-" in runtime
    for device in entries
    if device.get("isAvailable", False)
]
if requested:
    candidates = [d for d in devices if d["udid"].lower() == requested.lower()]
    if not candidates:
        sys.exit("The requested UDID is not an available iOS simulator. Run: xcrun simctl list devices available")
else:
    candidates = [d for d in devices if d["state"] == "Booted"]
    if not candidates:
        sys.exit("No iOS simulator is booted. Boot one in Xcode, or pass its UDID to this script.")
    if len(candidates) > 1:
        choices = "\n".join("  " + d["udid"] + "  " + d["name"] for d in candidates)
        sys.exit("Multiple iOS simulators are booted. Pass one UDID:\n" + choices)
device = candidates[0]
print(device["udid"] + "\t" + device["state"] + "\t" + device["name"])
' "${1:-}")"
IFS=$'\t' read -r simulator_udid simulator_state simulator_name <<< "$simulator_selection"
printf 'Building Finders for %s (%s)\n' "$simulator_name" "$simulator_udid"

python3 Scripts/generate_project.py
# Keep default signing enabled: the simulator Keychain needs the generated app identifier.
xcodebuild -project Finders.xcodeproj -scheme Finders -configuration Debug \
  -sdk iphonesimulator -destination "id=$simulator_udid" \
  -derivedDataPath .build/Simulator build

if [[ "$simulator_state" != "Booted" ]]; then
  xcrun simctl boot "$simulator_udid"
fi
xcrun simctl bootstatus "$simulator_udid" -b
xcrun simctl install "$simulator_udid" .build/Simulator/Build/Products/Debug-iphonesimulator/Finders.app
xcrun simctl launch --terminate-running-process "$simulator_udid" kr.ac.konkuk.finders.ios
