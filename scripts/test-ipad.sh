#!/bin/bash
# Runs the large-screen UI tests (split view, keyboard) on one iPad simulator, then shuts it down again, also when a
# test fails. scripts/test.sh runs everything on an iPhone, where these tests skip themselves.
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE_NAME="${METRIOWL_TEST_IPAD:-MetriOwl Test iPad}"
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]]
runtimes.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(runtimes[-1]["identifier"])')
DEVICE_TYPE=$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
types = [t["identifier"] for t in json.load(sys.stdin)["devicetypes"] if t["name"].startswith("iPad Pro") and "11" in t["name"]]
print(sorted(types)[-1])')
UDID=$(xcrun simctl list devices -j | python3 -c "
import json, sys
for runtime, devices in json.load(sys.stdin)['devices'].items():
    if runtime == '$RUNTIME':
        for d in devices:
            if d['name'] == '$DEVICE_NAME' and d['isAvailable']:
                print(d['udid']); break
")
if [ -z "$UDID" ]; then
  UDID=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$RUNTIME")
fi
cleanup() { xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; }
trap cleanup EXIT

SIGNING=()
if [ -n "${CI:-}" ]; then
  SIGNING=(CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual)
fi

set -o pipefail
xcodebuild test \
  -project MetriOwl.xcodeproj \
  -scheme MetriOwl \
  -destination "id=$UDID" \
  -derivedDataPath build/DerivedData \
  -resultBundlePath "build/Tests-iPad-$(date +%Y%m%d-%H%M%S).xcresult" \
  -only-testing:MetriOwlUITests/LargeScreenUITests \
  ${SIGNING[@]+"${SIGNING[@]}"} \
  -quiet
