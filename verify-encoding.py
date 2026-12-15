"""Reject damaged source text before it becomes a signed or unsigned iOS app."""
import argparse
import hashlib
import json
import struct
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--require-manifest', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parent
manifest = root / 'source-utf8-sha256.json'
if args.require_manifest and not manifest.is_file():
    raise SystemExit('Missing UTF-8 source hash manifest; regenerate with prepare_ios_upload.py.')
verified = 0
if manifest.is_file():
    for name, expected in json.loads(manifest.read_text(encoding='utf-8')).items():
        file = root / name
        if not file.resolve().is_relative_to(root) or not file.is_file():
            raise SystemExit('Invalid or missing source path: ' + name)
        text = file.read_text(encoding='utf-8')
        if hashlib.sha256(text.replace('\r\n', '\n').encode('utf-8')).hexdigest() != expected:
            raise SystemExit('Source content changed during transfer: ' + name)
        verified += 1
for file in (root / 'BridgeChat').glob('*.swift'):
    text = file.read_text(encoding='utf-8')
    if '\ufffd' in text:
        raise SystemExit('Damaged Unicode replacement characters in: ' + file.name)
ui = (root / 'BridgeChat/BridgeChatApp.swift').read_text(encoding='utf-8')
for expected in ('欢迎回来', '登录', '用户名', '聊天', '设置', '绑定卡密', '输入卡密'):
    if expected not in ui:
        raise SystemExit('Missing expected Chinese UI text: ' + ascii(expected))
emoji = json.loads((root / 'emoji-assets-sha256.json').read_text(encoding='utf-8'))
if emoji.get('version') != 'v17.0.3' or len(emoji.get('assets', {})) != 24:
    raise SystemExit('Bundled emoji manifest is incomplete.')
for code, expected in emoji['assets'].items():
    if not code.isascii() or not all(c in '0123456789abcdef' for c in code):
        raise SystemExit('Invalid bundled emoji name.')
    imageset = root / 'BridgeChat/Assets.xcassets' / f'emoji-{code}.imageset'
    contents = json.loads((imageset / 'Contents.json').read_text(encoding='utf-8'))
    if contents.get('images') != [{'filename': f'{code}.png', 'idiom': 'universal'}]:
        raise SystemExit('Bundled emoji is missing from the asset catalog: ' + code)
    png = (imageset / f'{code}.png').read_bytes()
    if (png[:8] != b'\x89PNG\r\n\x1a\n' or struct.unpack('>II', png[16:24]) != (72, 72)
            or hashlib.sha256(png).hexdigest() != expected or f'code: "{code}"' not in ui):
        raise SystemExit('Bundled emoji mismatch: ' + code)
print(json.dumps({'ok': True, 'manifest_files_verified': verified,
                  'chinese_ui_text_verified': True, 'bundled_emoji_verified': len(emoji['assets'])}))
