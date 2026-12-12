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

xcodebuild -version | tee "$build_root/xcode-version.txt"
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
python3 - "$ipa" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as archive:
    executable = archive.read('Payload/BridgeChat.app/BridgeChat')
    for phrase in ('欢迎回来', '登录', '用户名', '激活使用权限', '你的会话'):
        if phrase.encode('utf-8') not in executable:
            raise SystemExit('Built app is missing Chinese UI text: ' + ascii(phrase))
print('Built app Chinese UTF-8 text verified.')
PY
(cd "$artifact_dir" && shasum -a 256 "$(basename "$ipa")" > "$(basename "$ipa").sha256")
cp "$build_root/xcode-version.txt" "$artifact_dir/xcode-version.txt"
if [[ -n "${GITHUB_SHA:-}" ]]; then
  printf '%s\n' "$GITHUB_SHA" > "$artifact_dir/source-commit.txt"
fi
cat "$artifact_dir/ipa-validation.json"
printf '\nUnsigned device IPA: %s\nSign it with your own certificate and matching provisioning profile before installation.\n' "$ipa"
