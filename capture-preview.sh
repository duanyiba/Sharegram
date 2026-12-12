#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
artifact_dir="$1"
build_root="$2"
xcodebuild build -project BridgeChat.xcodeproj -scheme BridgeChat -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$build_root/SimulatorData" CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES \
  > "$build_root/simulator-build.log" 2>&1
xcrun simctl list devices available -j > "$build_root/simulators.json"
device="$(python3 - "$build_root/simulators.json" <<'PY'
import json, sys
rows = [device for runtime, devices in json.load(open(sys.argv[1]))['devices'].items()
        if 'iOS' in runtime for device in devices if device.get('isAvailable') and device['name'].startswith('iPhone')]
if not rows:
    raise SystemExit('No available iPhone simulator.')
rows.sort(key=lambda device: (device['name'] != 'iPhone 16', device['name']))
print(rows[0]['udid'])
PY
)"
cleanup() { xcrun simctl shutdown "$device" >/dev/null 2>&1 || true; }
trap cleanup EXIT
xcrun simctl boot "$device" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100
xcrun simctl ui "$device" appearance light
xcrun simctl install "$device" "$build_root/SimulatorData/Build/Products/Debug-iphonesimulator/BridgeChat.app"
xcrun simctl launch "$device" app.bridgechat.ios -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
sleep 5
xcrun simctl io "$device" screenshot "$artifact_dir/ios-login-preview.png"
swift verify-preview.swift "$artifact_dir/ios-login-preview.png" > "$artifact_dir/ios-login-ocr.json"
