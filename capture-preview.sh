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

# Dedicated devices cannot inherit a signed-in session. These checks only change
# normal locale, appearance and Dynamic Type settings, never authentication.
xcrun simctl list runtimes -j > "$build_root/simulator-runtimes.json"
xcrun simctl list devicetypes -j > "$build_root/simulator-types.json"
xcrun simctl help ui > "$build_root/simctl-ui-help.txt" 2>&1
touch "$build_root/preview-created-devices.txt"
cleanup() {
  while IFS= read -r created; do
    [[ -n "$created" ]] || continue
    xcrun simctl shutdown "$created" >/dev/null 2>&1 || true
    xcrun simctl delete "$created" >/dev/null 2>&1 || true
  done < "$build_root/preview-created-devices.txt"
}
trap cleanup EXIT

python3 - "$build_root" <<'PY'
from pathlib import Path
import json, os, subprocess, sys
root = Path(sys.argv[1])
minimum = int(os.environ.get('BRIDGECHAT_MIN_SDK_MAJOR', '26'))
runtimes = [r for r in json.loads((root/'simulator-runtimes.json').read_text())['runtimes']
            if r.get('isAvailable') and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-')
            and int(r['version'].split('.')[0]) >= minimum]
if not runtimes:
    raise SystemExit(f'No available iOS {minimum}+ runtime; native glass screenshots are required.')
runtime = max(runtimes, key=lambda r: tuple(map(int, r['version'].split('.'))))
types = json.loads((root/'simulator-types.json').read_text())['devicetypes']
phones = {d['name']: d for d in types if d['name'].startswith('iPhone')}
created_path = root/'preview-created-devices.txt'
def create(role, candidates):
    attempts = []
    for name in candidates:
        if name not in phones:
            continue
        result = subprocess.run(['xcrun', 'simctl', 'create', f'BridgeChat-{role}-{os.getpid()}',
                                 phones[name]['identifier'], runtime['identifier']], text=True, capture_output=True)
        if result.returncode:
            attempts.append({'device': name, 'result': 'not_supported_by_runtime'})
            continue
        device = result.stdout.strip()
        with created_path.open('a') as output:
            output.write(device+'\n')
        # create may accept a hardware/runtime combination that cannot boot.
        try:
            subprocess.run(['xcrun', 'simctl', 'boot', device], check=True, capture_output=True, timeout=30)
            subprocess.run(['xcrun', 'simctl', 'bootstatus', device, '-b'], check=True, capture_output=True, timeout=150)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            subprocess.run(['xcrun', 'simctl', 'shutdown', device], capture_output=True)
            subprocess.run(['xcrun', 'simctl', 'delete', device], capture_output=True)
            attempts.append({'device': name, 'result': 'could_not_boot'})
            continue
        subprocess.run(['xcrun', 'simctl', 'shutdown', device], check=True, capture_output=True)
        return {'udid': device, 'name': name, 'device_type': phones[name]['identifier'],
                'runtime': runtime['identifier'], 'runtime_version': runtime['version'], 'attempts': attempts}
    raise SystemExit(f'Could not boot a dedicated {role} iPhone simulator.')
primary_names = ['iPhone 17', 'iPhone 18 Pro', 'iPhone 16', 'iPhone 17 Pro', 'iPhone 15']
primary = create('standard', primary_names + sorted(set(phones)-set(primary_names)))
compact = create('compact', ['iPhone SE (3rd generation)', 'iPhone 13 mini', 'iPhone 12 mini',
                              'iPhone 17e', 'iPhone 16e', 'iPhone 16', 'iPhone 15'])
selection = {'standard': primary, 'compact': compact,
             'compact_note': 'Actual model and image dimensions are reported; compact uses the first supported candidate.'}
(root/'simulator-selection.json').write_text(json.dumps(selection, indent=2), encoding='utf-8')
print(json.dumps(selection))
PY

standard="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["standard"]["udid"])' "$build_root/simulator-selection.json")"
compact="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["compact"]["udid"])' "$build_root/simulator-selection.json")"
for device in "$standard" "$compact"; do
  xcrun simctl boot "$device"
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" "$build_root/SimulatorData/Build/Products/Debug-iphonesimulator/BridgeChat.app"
  xcrun simctl shutdown "$device"
done

capture() {
  local device="$1" role="$2" case_name="$3" appearance="$4" content_size="$5"
  xcrun simctl boot "$device" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$device" -b
  xcrun simctl status_bar "$device" override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100
  xcrun simctl ui "$device" appearance "$appearance"
  xcrun simctl ui "$device" content_size "$content_size"
  xcrun simctl terminate "$device" app.bridgechat.ios >/dev/null 2>&1 || true
  xcrun simctl launch "$device" app.bridgechat.ios -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
  sleep 4
  xcrun simctl io "$device" screenshot "$artifact_dir/ios-login-$case_name.png"
  python3 - "$build_root" "$artifact_dir" "$role" "$case_name" "$appearance" "$content_size" <<'PY'
from pathlib import Path
import json, subprocess, sys
root, artifacts = map(Path, sys.argv[1:3])
role, case, appearance, size = sys.argv[3:]
device = json.loads((root/'simulator-selection.json').read_text())[role]
def actual(setting):
    return subprocess.check_output(['xcrun', 'simctl', 'ui', device['udid'], setting], text=True).strip()
row = {'case': case, 'role': role, 'device': device['name'], 'runtime': device['runtime_version'],
       'appearance': appearance, 'content_size': size, 'actual_appearance': actual('appearance'),
       'actual_content_size': actual('content_size'), 'screenshot': f'ios-login-{case}.png'}
if row['actual_appearance'] != appearance or row['actual_content_size'] != size:
    raise SystemExit('Simulator appearance or Dynamic Type did not match the requested preview case: '+json.dumps(row))
with (root/'preview-cases.jsonl').open('a', encoding='utf-8') as output:
    output.write(json.dumps(row, ensure_ascii=False)+'\n')
PY
  xcrun simctl shutdown "$device"
}

capture "$standard" standard light light large
capture "$standard" standard dark dark large
capture "$compact" compact compact light large
capture "$standard" standard large-type dark extra-extra-extra-large

# Save every raw screenshot before OCR so an engine failure cannot hide other layouts.
cp "$artifact_dir/ios-login-light.png" "$artifact_dir/ios-login-preview.png"
cp "$build_root/simulator-selection.json" "$artifact_dir/simulator-selection.json"
xcrun swiftc verify-preview.swift -o "$build_root/verify-preview" > "$build_root/preview-ocr-build.log" 2>&1
python3 - "$build_root" "$artifact_dir" <<'PY'
import json, shutil, subprocess, sys
from pathlib import Path
root, artifacts = map(Path, sys.argv[1:])
cases = [json.loads(line) for line in (root/'preview-cases.jsonl').read_text(encoding='utf-8').splitlines()]
for row in cases:
    case = row['case']
    output = artifacts/f'ios-login-{case}-ocr.json'
    error_log = artifacts/f'ios-login-{case}-ocr-stderr.txt'
    try:
        with output.open('wb') as stdout, error_log.open('wb') as stderr:
            result = subprocess.run([str(root/'verify-preview'), str(artifacts/row['screenshot']), case],
                                    stdout=stdout, stderr=stderr, timeout=150)
        row['ocr_exit_code'] = result.returncode
        try:
            row['ocr'] = json.loads(output.read_text(encoding='utf-8'))
        except (ValueError, UnicodeError):
            row['ocr'] = {'ok': False, 'case': case, 'error': 'OCR process returned no valid JSON; inspect stderr.',
                          'exit_code': result.returncode}
            output.write_text(json.dumps(row['ocr'], indent=2), encoding='utf-8')
    except subprocess.TimeoutExpired:
        row['ocr_exit_code'] = -1
        row['ocr'] = {'ok': False, 'case': case, 'error': 'OCR process exceeded the 150-second limit.'}
        output.write_text(json.dumps(row['ocr'], indent=2), encoding='utf-8')
    except OSError as error:
        row['ocr_exit_code'] = -1
        row['ocr'] = {'ok': False, 'case': case, 'error': str(error)}
        output.write_text(json.dumps(row['ocr'], indent=2), encoding='utf-8')
shutil.copyfile(artifacts/'ios-login-light-ocr.json', artifacts/'ios-login-ocr.json')
passed = len(cases) == 4 and all(row['ocr_exit_code'] == 0 and row['ocr'].get('ok') is True for row in cases)
report = {'ok': passed, 'cases': cases,
          'scope': 'Unauthenticated native login rendering only; no Telegram credentials, chat fixtures or authentication bypass.',
          'limitations': 'OCR checks visible Chinese text and image dimensions; signed-device, interactive keyboard, authenticated chat and screen-reader checks are separate.'}
(artifacts/'preview-validation.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
if not passed:
    raise SystemExit('Missing or failed native login preview case.')
PY
