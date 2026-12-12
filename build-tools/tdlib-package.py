"""Package a pinned TDLib build; native smoke test does not authorize any account."""
import argparse
import ctypes
import hashlib
import json
from pathlib import Path
import shutil
import struct
import time
import zipfile

TD_COMMIT = 'ba53e6aefe05047ca11c476bfad519c5d580e7d5'
VCPKG_COMMIT = 'eeea3b495f0a87a93726db1c63c729668c71dda4'


def smoke(dll):
    raw = dll.read_bytes()
    assert raw[:2] == b'MZ'
    offset = struct.unpack_from('<I', raw, 0x3C)[0]
    assert raw[offset:offset + 4] == b'PE\0\0'
    assert struct.unpack_from('<H', raw, offset + 4)[0] == 0x8664, 'Expected Windows x64'
    library = ctypes.CDLL(str(dll.resolve()))
    definitions = {
        'td_json_client_create': ([], ctypes.c_void_p),
        'td_json_client_send': ([ctypes.c_void_p, ctypes.c_char_p], None),
        'td_json_client_receive': ([ctypes.c_void_p, ctypes.c_double], ctypes.c_char_p),
        'td_json_client_execute': ([ctypes.c_void_p, ctypes.c_char_p], ctypes.c_char_p),
        'td_json_client_destroy': ([ctypes.c_void_p], None),
    }
    for name, (args, result) in definitions.items():
        method = getattr(library, name)
        method.argtypes, method.restype = args, result
    library.td_json_client_execute(None, b'{"@type":"setLogVerbosityLevel","new_verbosity_level":0}')
    pointer = library.td_json_client_create()
    assert pointer
    states = []
    try:
        library.td_json_client_send(pointer, b'{"@type":"getAuthorizationState"}')
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            response = library.td_json_client_receive(pointer, .2)
            if response:
                value = json.loads(response)
                state = value.get('authorization_state', value).get('@type')
                if state == 'authorizationStateWaitTdlibParameters':
                    states.append(state)
                    break
        assert states, 'Native client did not initialize'
        library.td_json_client_send(pointer, b'{"@type":"close"}')
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            response = library.td_json_client_receive(pointer, .2)
            if response:
                value = json.loads(response)
                state = value.get('authorization_state', value).get('@type')
                if state == 'authorizationStateClosed':
                    states.append(state)
                    break
        assert states[-1] == 'authorizationStateClosed', 'Native client did not close cleanly'
    finally:
        library.td_json_client_destroy(pointer)
    return {'ok': True, 'platform': 'windows-x64', 'exports': list(definitions), 'states': states,
            'account_authorized': False, 'credentials_supplied': False}


def main():
    parser = argparse.ArgumentParser()
    for name in ('dll', 'source', 'vcpkg', 'output'):
        parser.add_argument('--' + name, type=Path, required=True)
    args = parser.parse_args()
    report = smoke(args.dll)
    args.output.mkdir(parents=True, exist_ok=True)
    files = {
        'tdjson.dll': args.dll,
        'LICENSE-TDLIB.txt': args.source / 'LICENSE_1_0.txt',
        'LICENSE-OPENSSL.txt': args.vcpkg / 'installed/x64-windows-static/share/openssl/copyright',
        'LICENSE-ZLIB.txt': args.vcpkg / 'installed/x64-windows-static/share/zlib/copyright',
    }
    manifest = {'schema': 1, 'kind': 'tdlib-runtime', 'version': '1.8.72', 'platform': 'windows-x64',
                'source_commit': TD_COMMIT, 'dependency_commit': VCPKG_COMMIT,
                'files': {name: hashlib.sha256(path.read_bytes()).hexdigest() for name, path in files.items()}}
    archive_path = args.output / 'bridgechat-tdlib-1.8.72-windows-x64.zip'
    with zipfile.ZipFile(archive_path, 'x', zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        archive.writestr('manifest.json', json.dumps(manifest, sort_keys=True, indent=2))
        for name, path in files.items():
            archive.write(path, name)
    with zipfile.ZipFile(archive_path) as archive:
        assert archive.testzip() is None
    release = {'archive_sha256': hashlib.sha256(archive_path.read_bytes()).hexdigest(),
               'archive_size': archive_path.stat().st_size, 'manifest': manifest}
    (args.output / 'tdlib-release.json').write_text(json.dumps(release, sort_keys=True, indent=2), encoding='utf-8')
    (args.output / 'native-smoke.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps({'ok': True, 'archive_size': release['archive_size'], 'archive_sha256': release['archive_sha256']}))


if __name__ == '__main__':
    main()
