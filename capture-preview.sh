#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
artifact_dir="$1"
build_root="$2"
simctl_bounded() {
  python3 - "$@" <<'PY'
import subprocess, sys
args = sys.argv[1:]
limit = 90 if args[0] == 'install' else 45
try:
    result = subprocess.run(['xcrun', 'simctl', *args], timeout=limit)
except subprocess.TimeoutExpired:
    print(f'simctl {args[0]} exceeded {limit} seconds', file=sys.stderr)
    sys.exit(124)
sys.exit(result.returncode)
PY
}
xcodebuild build -project BridgeChat.xcodeproj -scheme BridgeChat -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$build_root/SimulatorData" CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES \
  > "$build_root/simulator-build.log" 2>&1

# Dedicated devices cannot inherit a signed-in session. These checks only change
# normal locale, appearance and Dynamic Type settings, never authentication.
simctl_bounded list runtimes -j > "$build_root/simulator-runtimes.json"
simctl_bounded list devicetypes -j > "$build_root/simulator-types.json"
simctl_bounded help ui > "$build_root/simctl-ui-help.txt" 2>&1
simctl_bounded help io > "$build_root/simctl-io-help.txt" 2>&1
cp "$build_root/simctl-io-help.txt" "$artifact_dir/simctl-io-help.txt"
touch "$build_root/preview-created-devices.txt"
cleanup() {
  python3 - "$build_root" <<'PY'
from pathlib import Path
import json, subprocess, sys
root = Path(sys.argv[1])
results = []
selection_path = root/'simulator-selection.json'
selection = json.loads(selection_path.read_text()) if selection_path.exists() else {}
preserved = (selection.get('standard') or {}).get('udid')
for device in dict.fromkeys((root/'preview-created-devices.txt').read_text().splitlines()):
    if not device:
        continue
    if device == preserved:
        results.append({'device': device, 'action': 'preserve_for_authenticated_previews'})
        continue
    for action in ('shutdown', 'delete'):
        try:
            result = subprocess.run(['xcrun', 'simctl', action, device], capture_output=True, text=True, timeout=60)
            results.append({'device': device, 'action': action, 'returncode': result.returncode,
                            'stderr': result.stderr[-2000:]})
        except subprocess.TimeoutExpired:
            results.append({'device': device, 'action': action, 'timeout_seconds': 60})
(root/'preview-cleanup.json').write_text(json.dumps(results, indent=2), encoding='utf-8')
PY
}
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

python3 - "$build_root" "$artifact_dir" <<'PY'
from pathlib import Path
import json, os, subprocess, sys
root, artifacts = map(Path, sys.argv[1:])
minimum = int(os.environ.get('BRIDGECHAT_MIN_SDK_MAJOR', '26'))
runtimes = [r for r in json.loads((root/'simulator-runtimes.json').read_text())['runtimes']
            if r.get('isAvailable') and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-')
            and int(r['version'].split('.')[0]) >= minimum]
if not runtimes:
    raise SystemExit(f'No available iOS {minimum}+ runtime; native glass screenshots are required.')
# Use installed generic iOS runtimes, preferring a stable named iOS runtime.
# No visionOS, watchOS or unavailable runtime can enter the candidate list.
runtimes.sort(key=lambda r: (tuple(map(int, r['version'].split('.'))),
                             -len(r['identifier'])), reverse=True)
types = json.loads((root/'simulator-types.json').read_text())['devicetypes']
phones = {d['name']: d for d in types if d['name'].startswith('iPhone')}
created_path = root/'preview-created-devices.txt'
diagnostics = {'available_runtimes': [{'identifier': r['identifier'], 'version': r['version']} for r in runtimes],
               'available_iphone_types': sorted(phones), 'attempts': []}
def save_diagnostics():
    data = json.dumps(diagnostics, indent=2)
    (root/'simulator-device-diagnostics.json').write_text(data, encoding='utf-8')
    (artifacts/'simulator-device-diagnostics.json').write_text(data, encoding='utf-8')
def save_selection(selection):
    data = json.dumps(selection, indent=2)
    (root/'simulator-selection.json').write_text(data, encoding='utf-8')
    (artifacts/'simulator-selection.json').write_text(data, encoding='utf-8')
def text_tail(value):
    if isinstance(value, bytes):
        value = value.decode('utf-8', errors='replace')
    return (value or '')[-4000:]
def record(role, name, result, stage, outcome=None, runtime=None):
    item = {'role': role, 'device': name, 'result': result, 'stage': stage}
    if runtime is not None:
        item.update(runtime=runtime['identifier'], runtime_version=runtime['version'])
    if outcome is not None:
        item.update(returncode=getattr(outcome, 'returncode', None),
                    stdout=text_tail(getattr(outcome, 'stdout', '')),
                    stderr=text_tail(getattr(outcome, 'stderr', '')))
        if isinstance(outcome, subprocess.TimeoutExpired):
            item['timeout_seconds'] = outcome.timeout
    diagnostics['attempts'].append(item)
    save_diagnostics()
    return item
save_diagnostics()
def create(role, candidates):
    import time
    attempts = []
    deadline = time.monotonic() + 210
    for name in dict.fromkeys(candidates):
        if time.monotonic() >= deadline:
            break
        if name not in phones:
            attempts.append(record(role, name, 'device_type_not_installed', 'select'))
            continue
        # A newest runtime may support only one hardware family (for example Duo).
        # Try every installed supported runtime for each preferred phone before
        # falling back to a different phone or a device with multiple displays.
        for runtime in runtimes:
            if time.monotonic() >= deadline:
                break
            try:
                result = subprocess.run(['xcrun', 'simctl', 'create', f'BridgeChat-{role}-{os.getpid()}',
                                         phones[name]['identifier'], runtime['identifier']], text=True,
                                        capture_output=True, timeout=min(20, max(1, deadline - time.monotonic())))
            except subprocess.TimeoutExpired as error:
                attempts.append(record(role, name, 'create_timeout', 'create', error, runtime))
                continue
            if result.returncode:
                attempts.append(record(role, name, 'create_failed', 'create', result, runtime))
                continue
            device = result.stdout.strip()
            with created_path.open('a') as output:
                output.write(device+'\n')
            # create may accept a hardware/runtime combination that cannot boot.
            stage = 'boot'
            try:
                subprocess.run(['xcrun', 'simctl', 'boot', device], check=True, text=True, capture_output=True,
                               timeout=min(30, max(1, deadline - time.monotonic())))
                stage = 'bootstatus'
                subprocess.run(['xcrun', 'simctl', 'bootstatus', device, '-b'], check=True, text=True, capture_output=True,
                               timeout=min(100, max(1, deadline - time.monotonic())))
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                attempts.append(record(role, name, 'could_not_boot', stage, error, runtime))
                # Owned failed devices are cleaned by the bounded EXIT handler.
                continue
            # Keep this verified device booted for installation and every capture.
            # Repeated shutdown/boot cycles can hang CoreSimulator on hosted runners.
            record(role, name, 'selected', 'bootstatus', runtime=runtime)
            return {'udid': device, 'name': name, 'device_type': phones[name]['identifier'],
                    'runtime': runtime['identifier'], 'runtime_version': runtime['version'],
                    'screenshot_display': 1, 'attempts': attempts}
    raise SystemExit(f'Could not boot a dedicated {role} iPhone simulator.')
primary_names = ['iPhone 17', 'iPhone 18 Pro', 'iPhone 16', 'iPhone 17 Pro', 'iPhone 15']
fallback_names = sorted(set(phones)-set(primary_names), key=lambda name: ('Duo' in name, name))
primary = create('standard', primary_names + fallback_names)
# Publish the known-good standard selection now. An unavailable compact device
# must not prevent the separate fixture host from inspecting real view layouts.
selection = {'standard': primary, 'compact': None, 'compact_device_tested': False,
             'compact_substituted': False, 'compact_status': 'selection_pending'}
save_selection(selection)
# Hosted runners can stall indefinitely while creating a second CoreSimulator.
# Capture the compact layout on the verified standard device and report the
# missing small-device test explicitly. The authenticated fixtures reuse it.
compact = dict(primary)
compact['role'] = 'standard_device_reused_for_compact_layout'
selection.update(compact=compact, compact_device_tested=False,
                 compact_substituted=True, compact_status='standard_device_reused',
                 compact_substitution_reason='The compact layout used the already booted standard iPhone; no SE/mini simulator was created.',
                 compact_note='A compact content-size capture on a standard iPhone is not a small-screen device test.')
save_selection(selection)
print(json.dumps(selection))
PY

standard="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["standard"]["udid"])' "$build_root/simulator-selection.json")"
compact="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["compact"]["udid"])' "$build_root/simulator-selection.json")"
simctl_bounded install "$standard" "$build_root/SimulatorData/Build/Products/Debug-iphonesimulator/BridgeChat.app"
xcrun swiftc verify-frame.swift -o "$build_root/frame-check"

capture() {
  local device="$1" role="$2" case_name="$3" appearance="$4" content_size="$5"
  simctl_bounded status_bar "$device" override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100
  simctl_bounded ui "$device" appearance "$appearance"
  simctl_bounded ui "$device" content_size "$content_size"
  simctl_bounded terminate "$device" app.bridgechat.ios >/dev/null 2>&1 || true
  simctl_bounded launch "$device" app.bridgechat.ios -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
  sleep 4
  # Wait for two consecutive app frames. A launched process can briefly show
  # only the system status bar, particularly after switching to dark mode.
  local attempt stable=0
  for attempt in 1 2 3 4 5 6 7 8 9 10; do
    simctl_bounded io "$device" screenshot --display=1 "$artifact_dir/ios-login-$case_name.png"
    if "$build_root/frame-check" "$artifact_dir/ios-login-$case_name.png"; then
      stable=$((stable + 1))
      if (( stable >= 2 )); then break; fi
    else
      stable=0
    fi
    sleep 1
  done
  if (( stable < 2 )); then
    echo "Login screen did not render two stable app frames: $case_name" >&2
    return 1
  fi
  python3 - "$build_root" "$artifact_dir" "$role" "$case_name" "$appearance" "$content_size" <<'PY'
from pathlib import Path
import json, subprocess, sys
root, artifacts = map(Path, sys.argv[1:3])
role, case, appearance, size = sys.argv[3:]
device = json.loads((root/'simulator-selection.json').read_text())[role]
def actual(setting):
    return subprocess.check_output(['xcrun', 'simctl', 'ui', device['udid'], setting], text=True, timeout=30).strip()
row = {'case': case, 'role': role, 'device': device['name'], 'runtime': device['runtime_version'],
       'screenshot_display': 1,
       'appearance': appearance, 'content_size': size, 'actual_appearance': actual('appearance'),
       'actual_content_size': actual('content_size'), 'screenshot': f'ios-login-{case}.png'}
if role == 'compact':
    selection = json.loads((root/'simulator-selection.json').read_text())
    row.update(compact_device_tested=selection['compact_device_tested'],
               compact_substituted=selection['compact_substituted'],
               compact_substitution_reason=selection['compact_substitution_reason'])
if row['actual_appearance'] != appearance or row['actual_content_size'] != size:
    raise SystemExit('Simulator appearance or Dynamic Type did not match the requested preview case: '+json.dumps(row))
with (root/'preview-cases.jsonl').open('a', encoding='utf-8') as output:
    output.write(json.dumps(row, ensure_ascii=False)+'\n')
PY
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
                                    stdout=stdout, stderr=stderr, timeout=25)
        row['ocr_exit_code'] = result.returncode
        try:
            row['ocr'] = json.loads(output.read_text(encoding='utf-8'))
        except (ValueError, UnicodeError):
            row['ocr'] = {'ok': False, 'case': case, 'error': 'OCR process returned no valid JSON; inspect stderr.',
                          'exit_code': result.returncode}
            output.write_text(json.dumps(row['ocr'], indent=2), encoding='utf-8')
    except subprocess.TimeoutExpired:
        row['ocr_exit_code'] = -1
        row['ocr'] = {'ok': False, 'case': case, 'error': 'OCR process exceeded the 25-second limit.'}
        output.write_text(json.dumps(row['ocr'], indent=2), encoding='utf-8')
    except OSError as error:
        row['ocr_exit_code'] = -1
        row['ocr'] = {'ok': False, 'case': case, 'error': str(error)}
        output.write_text(json.dumps(row['ocr'], indent=2), encoding='utf-8')
shutil.copyfile(artifacts/'ios-login-light-ocr.json', artifacts/'ios-login-ocr.json')
selection = json.loads((root/'simulator-selection.json').read_text(encoding='utf-8'))
compact_tested = selection.get('compact_device_tested') is True and any(row['case'] == 'compact' for row in cases)
ocr_passed = len(cases) == 4 and all(row['ocr_exit_code'] == 0 and row['ocr'].get('ok') is True for row in cases)
passed = ocr_passed
report = {'ok': passed, 'cases': cases,
          'ocr_passed': ocr_passed, 'compact_device_tested': compact_tested,
          'compact_substituted': selection.get('compact_substituted', False),
          'compact_substitution_reason': selection.get('compact_substitution_reason'),
          'scope': 'Unauthenticated native login rendering only; no Telegram credentials, chat fixtures or authentication bypass.',
          'limitations': 'OCR checks visible Chinese text and image dimensions. The compact case reuses the standard simulator when compact_substituted is true; it does not validate a separate compact device. Signed-device, interactive keyboard, authenticated chat and screen-reader checks are separate.'}
(artifacts/'preview-validation.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
if not passed:
    raise SystemExit('Missing or failed native login preview case.')
PY
