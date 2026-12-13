#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'This script requires macOS and Xcode with the iPhoneOS SDK.' >&2
  exit 1
fi
command -v xcodebuild >/dev/null
command -v python3 >/dev/null
if [[ -n "${GITHUB_SHA:-}" ]]; then
  python3 verify-encoding.py --require-manifest
else
  python3 verify-encoding.py
fi

# Use a new build directory so a failed build cannot publish an old IPA.
mkdir -p build
build_root="$(mktemp -d "$PWD/build/unsigned.XXXXXX")"
artifact_dir="$build_root/artifacts"
mkdir -p "$artifact_dir" "$build_root/package/Payload"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  printf 'artifact_dir=%s\n' "$artifact_dir" >> "$GITHUB_OUTPUT"
  printf 'build_root=%s\n' "$build_root" >> "$GITHUB_OUTPUT"
fi

# Fail before compilation if the selected toolchain cannot compile native glass.
# CI explicitly requires 27; a local Mac may use any SDK from 26 onward.
xcodebuild -version | tee "$build_root/xcode-version.txt"
python3 - "$artifact_dir/build-environment.json" <<'PY'
import json, os, re, subprocess, sys
def command(*args):
    return subprocess.check_output(args, text=True).strip()
minimum = int(os.environ.get('BRIDGECHAT_MIN_SDK_MAJOR', '26'))
if minimum < 26:
    raise SystemExit('The build requires at least the iOS 26 SDK for native Liquid Glass.')
xcode = command('xcodebuild', '-version')
match = re.search(r'^Xcode (\d+)', xcode)
device_sdk = command('xcrun', '--sdk', 'iphoneos', '--show-sdk-version')
simulator_sdk = command('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version')
if not match or min(int(match[1]), int(device_sdk.split('.')[0]), int(simulator_sdk.split('.')[0])) < minimum:
    raise SystemExit(f'Xcode and iOS SDK {minimum}+ required; selected {xcode}, device {device_sdk}, simulator {simulator_sdk}.')
report = {
    'ok': True, 'xcode': xcode, 'iphoneos_sdk': device_sdk,
    'iphonesimulator_sdk': simulator_sdk, 'minimum_sdk_major': minimum,
    'deployment_target': '15.0', 'native_glass_api_available': True,
    'developer_dir': command('xcode-select', '-p'),
    'host_architecture': command('uname', '-m'), 'macos': command('sw_vers', '-productVersion'),
    'runner_image': os.environ.get('ImageOS'), 'runner_image_version': os.environ.get('ImageVersion'),
    'source_commit': os.environ.get('GITHUB_SHA'),
    'validation_scope': 'Selected compiler and SDK; device installation is a separate check.',
}
with open(sys.argv[1], 'w', encoding='utf-8') as output:
    json.dump(report, output, indent=2)
print(json.dumps(report))
PY

# Execute state policy against decoded server responses before creating an IPA.
xcrun swiftc BridgeChat/APIClient.swift tests/service-state/main.swift -o "$build_root/service-state-check"
"$build_root/service-state-check" | tee "$artifact_dir/service-state-validation.txt"
python3 - "$build_root/APIModels.swift" <<'PY'
from pathlib import Path
import sys
source = Path('BridgeChat/APIClient.swift').read_text(encoding='utf-8')
marker = '/// Only the compiled API origin'
if marker not in source:
    raise SystemExit('API model boundary changed; update the isolated session test compilation.')
Path(sys.argv[1]).write_text(source.split(marker, 1)[0], encoding='utf-8')
PY
xcrun swiftc -parse-as-library "$build_root/APIModels.swift" BridgeChat/SessionStore.swift \
  tests/session/SessionChecks.swift tests/session/SearchChecks.swift -o "$build_root/session-check"
"$build_root/session-check" | tee "$artifact_dir/session-validation.txt"
python3 - "$build_root/OpusCheck.swift" <<'PY'
from pathlib import Path
import sys
s = Path('BridgeChat/BridgeChatApp.swift').read_text('utf8')
opus = s[s.index("private enum OpusVoice {"):s.index("private struct LocalMediaPreview:")]
Path(sys.argv[1]).write_text("import Foundation\n" + opus + '''
@main struct Check {
    static func main() async {
        let source = Data(base64Encoded: "T2dnUwACAAAAAAAAAAA0EgAAAAAAAJC1h3EBE09wdXNIZWFkAQE4AYC7AAAAAABPZ2dTAAAAAAAAAAAAADQSAAABAAAABJvfWQEQT3B1c1RhZ3MAAAAAAAAAAE9nZ1MABIAWAAAAAAAANBIAAAIAAAAHfUQuBgMDAwMDA/j//vj//vj//vj//vj//vj//g==")!
        let result = await OpusVoice.caf(source)
        precondition(result?.count == 168 && result?.prefix(4) == Data("caff".utf8))
        let bad = await OpusVoice.caf(Data(source.dropLast()))
        precondition(bad == nil)
        print("PASS: 2 Opus packet and truncation checks")
    }
}
''',encoding='utf8')
PY
xcrun swiftc -parse-as-library "$build_root/OpusCheck.swift" -o "$build_root/opus-check"
"$build_root/opus-check" | tee -a "$artifact_dir/service-state-validation.txt"

xcodebuild archive \
  -project BridgeChat.xcodeproj -scheme BridgeChat -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$build_root/DerivedData" \
  -archivePath "$build_root/BridgeChat.xcarchive" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  DEVELOPMENT_TEAM='' PROVISIONING_PROFILE_SPECIFIER='' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO SKIP_INSTALL=NO \
  ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=YES \
  2>&1 | tee "$build_root/xcodebuild.log"

app="$build_root/BridgeChat.xcarchive/Products/Applications/BridgeChat.app"
test -d "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")"
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
  echo 'Unexpected app version; refusing to construct an artifact filename.' >&2
  exit 1
fi
ipa="$artifact_dir/BridgeChat-$version-unsigned.ipa"
# ditto preserves the executable mode and bundle layout needed by signing tools.
ditto "$app" "$build_root/package/Payload/BridgeChat.app"
ditto -c -k --norsrc --keepParent "$build_root/package/Payload" "$ipa"
python3 verify-unsigned-ipa.py "$ipa" > "$artifact_dir/ipa-validation.json"
python3 - "$artifact_dir" "$ipa" <<'PY'
from pathlib import Path
import json, plistlib, sys, zipfile
artifacts = Path(sys.argv[1])
report = json.loads((artifacts/'ipa-validation.json').read_text())
environment = json.loads((artifacts/'build-environment.json').read_text())
minimum = environment['minimum_sdk_major']
with zipfile.ZipFile(sys.argv[2]) as archive:
    info = plistlib.loads(archive.read('Payload/BridgeChat.app/Info.plist'))
def version(value):
    return tuple((list(map(int, value.split('.'))) + [0, 0])[:3])
if version(info.get('MinimumOSVersion', '0')) != (15, 0, 0):
    raise SystemExit('Archive changed the required iOS 15 minimum deployment target.')
for command in report['macho']['platform_commands']:
    if version(command['minimum_os']) != (15, 0, 0) or version(command['sdk'])[0] < minimum:
        raise SystemExit('The packaged executable does not match the required deployment target and SDK.')
environment['packaged_minimum_os'] = info['MinimumOSVersion']
environment['packaged_sdk'] = report['macho']['platform_commands'][0]['sdk']
environment['packaged_deployment_verified'] = True
(artifacts/'build-environment.json').write_text(json.dumps(environment, indent=2), encoding='utf-8')
PY
# Swift can inline short strings into instructions rather than contiguous UTF-8
# bytes. Verify source hashes here and actual rendering in capture-preview.sh.
if [[ -f source-utf8-sha256.json ]]; then
  cp source-utf8-sha256.json "$artifact_dir/source-utf8-sha256.json"
fi
(cd "$artifact_dir" && shasum -a 256 "$(basename "$ipa")" > "$(basename "$ipa").sha256")
cp "$build_root/xcode-version.txt" "$artifact_dir/xcode-version.txt"
if [[ -n "${GITHUB_SHA:-}" ]]; then
  printf '%s\n' "$GITHUB_SHA" > "$artifact_dir/source-commit.txt"
fi
cat "$artifact_dir/ipa-validation.json"
printf '\nUnsigned device IPA: %s\nSign it with your own certificate and matching provisioning profile before installation.\n' "$ipa"
