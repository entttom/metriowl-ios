#!/bin/bash
# Builds the app and runs every test target on one iPhone simulator (newest iOS available), then shuts the simulator
# down again, also when a test fails (global rule: no simulator stays running).
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE_NAME="${METRIOWL_TEST_DEVICE:-MetriOwl Test iPhone}"
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]]
runtimes.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(runtimes[-1]["identifier"])')
DEVICE_TYPE=$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
types = [t["identifier"] for t in json.load(sys.stdin)["devicetypes"] if t["name"].startswith("iPhone") and "Pro" in t["name"] and "Max" not in t["name"]]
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

# A fresh install, so the system has not decided about notifications yet (NotificationsUITests checks the real prompt).
xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
xcrun simctl uninstall "$UDID" com.metriowl.app >/dev/null 2>&1 || true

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
  -resultBundlePath "build/Tests-$(date +%Y%m%d-%H%M%S).xcresult" \
  ${SIGNING[@]+"${SIGNING[@]}"} \
  -quiet
