#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
: "${BRIDGECHAT_TEAM_ID:?Set BRIDGECHAT_TEAM_ID to your Apple Developer team ID}"
: "${BRIDGECHAT_PROFILE_NAME:?Set BRIDGECHAT_PROFILE_NAME to your installed distribution profile name}"
export BRIDGECHAT_SIGNING_IDENTITY="${BRIDGECHAT_SIGNING_IDENTITY:-Apple Distribution}"
export BRIDGECHAT_BUNDLE_ID="${BRIDGECHAT_BUNDLE_ID:-app.bridgechat.ios}"
export BRIDGECHAT_EXPORT_METHOD="${BRIDGECHAT_EXPORT_METHOD:-release-testing}"
case "$BRIDGECHAT_EXPORT_METHOD" in release-testing|ad-hoc|enterprise) ;; *) echo 'Use release-testing/ad-hoc or your authorized enterprise distribution method.' >&2; exit 1;; esac
command -v xcodebuild >/dev/null
command -v python3 >/dev/null
# Consult the locally installed Xcode rather than guessing its accepted export method.
build_help="$(xcodebuild -help 2>&1)"
if ! grep -q "$BRIDGECHAT_EXPORT_METHOD" <<< "$build_help"; then
  echo 'This Xcode does not advertise the selected export method; inspect xcodebuild -help and set BRIDGECHAT_EXPORT_METHOD.' >&2
  exit 1
fi
mkdir -p build
python3 - <<'PY'
import os, plistlib
options = {
    'method': os.environ['BRIDGECHAT_EXPORT_METHOD'], 'destination': 'export',
    'teamID': os.environ['BRIDGECHAT_TEAM_ID'], 'signingStyle': 'manual',
    'signingCertificate': os.environ['BRIDGECHAT_SIGNING_IDENTITY'],
    'provisioningProfiles': {os.environ['BRIDGECHAT_BUNDLE_ID']: os.environ['BRIDGECHAT_PROFILE_NAME']},
    'stripSwiftSymbols': True, 'thinning': '<none>',
}
with open('build/ExportOptions.plist', 'wb') as output:
    plistlib.dump(options, output)
PY
xcodebuild archive -project BridgeChat.xcodeproj -scheme BridgeChat -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/BridgeChat.xcarchive \
  CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$BRIDGECHAT_TEAM_ID" \
  PROVISIONING_PROFILE_SPECIFIER="$BRIDGECHAT_PROFILE_NAME" \
  CODE_SIGN_IDENTITY="$BRIDGECHAT_SIGNING_IDENTITY" PRODUCT_BUNDLE_IDENTIFIER="$BRIDGECHAT_BUNDLE_ID"
xcodebuild -exportArchive -archivePath build/BridgeChat.xcarchive \
  -exportPath build/export -exportOptionsPlist build/ExportOptions.plist
echo 'Signed IPA is in build/export. Keep certificate private keys and provisioning files outside source control.'
