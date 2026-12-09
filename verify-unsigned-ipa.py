#!/usr/bin/env python3
"""Verify a real, already-built BridgeChat device IPA using Python's stdlib.

Usage: python3 verify-unsigned-ipa.py path/to/BridgeChat-unsigned.ipa
Success: one JSON object on stdout. Failure: JSON on stderr and exit status 1.
This checks packaging/platform structure, not application behavior or installability.
An absent bundle signature/profile does not exclude a linker's ad-hoc Mach-O
signature, which is reported separately rather than treated as distribution signing.
Mach-O constants follow LLVM's authoritative BinaryFormat/MachO.h and MachO.def.
"""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import stat
import struct
import sys
import unicodedata
import zipfile

APP_ROOT = "Payload/BridgeChat.app/"
EXPECTED_BUNDLE_ID = "app.bridgechat.ios"
MAX_ARCHIVE_SIZE = 1024 * 1024 * 1024
MAX_EXPANDED_SIZE = 2 * MAX_ARCHIVE_SIZE
MAX_MEMBER_SIZE = 512 * 1024 * 1024
MAX_LOAD_COMMAND_BYTES = 4 * 1024 * 1024


class VerificationError(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise VerificationError(message)


def inspect_members(archive):
    members = archive.infolist()
    require(1 <= len(members) <= 20000, "ZIP member count is outside the allowed range.")
    result, aliases, total = {}, set(), 0
    for info in members:
        name = info.filename
        require(name == info.orig_filename and "\\" not in name and ":" not in name
                and all(ord(char) >= 32 for char in name), "ZIP contains an unsafe path.")
        normalized = name[:-1] if info.is_dir() else name
        parts = normalized.split("/")
        require(normalized and all(part not in ("", ".", "..") for part in parts),
                "ZIP contains an absolute, empty or traversing path.")
        for part in parts:
            require(not part.endswith((".", " ")), "ZIP contains an ambiguous path component.")
            require(not re.fullmatch(r"(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\..*)?", part),
                    "ZIP contains a reserved device path.")
        alias = unicodedata.normalize("NFC", normalized).casefold()
        require(alias not in aliases, "ZIP contains duplicate or case-aliased paths.")
        aliases.add(alias)
        mode = (info.external_attr >> 16) & 0xFFFF
        kind = stat.S_IFMT(mode)
        require(not stat.S_ISLNK(mode), "ZIP symbolic links are not allowed.")
        allowed_types = (0, stat.S_IFDIR) if info.is_dir() else (0, stat.S_IFREG)
        require(kind in allowed_types, "ZIP contains a special file.")
        require(not (info.flag_bits & 1), "Encrypted ZIP members are not allowed.")
        require(info.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED),
                "Unsupported ZIP compression method.")
        require(0 <= info.file_size <= MAX_MEMBER_SIZE, "ZIP member exceeds the size limit.")
        require(info.file_size <= max(1, info.compress_size) * 1000 + 1024 * 1024,
                "ZIP member compression ratio exceeds the limit.")
        total += info.file_size
        require(total <= MAX_EXPANDED_SIZE, "ZIP expanded size exceeds the limit.")
        lowered = normalized.casefold()
        root = APP_ROOT.casefold()
        require(lowered != root + "embedded.mobileprovision", "IPA contains an embedded provisioning profile.")
        require(lowered != root + "_codesignature" and not lowered.startswith(root + "_codesignature/"),
                "IPA contains an app-root code signature directory.")
        if parts[0].casefold() == "payload" and len(parts) > 1:
            require(parts[0] == "Payload" and parts[1] == "BridgeChat.app",
                    "Payload contains an unexpected app or incorrectly cased app path.")
        result[name] = info
    # A regular file must never also serve as another member's parent directory.
    regular = {unicodedata.normalize("NFC", name).casefold()
               for name, info in result.items() if not info.is_dir()}
    for name in result:
        components = name.rstrip("/").split("/")
        for end in range(1, len(components)):
            parent = unicodedata.normalize("NFC", "/".join(components[:end])).casefold()
            require(parent not in regular, "ZIP has a file/directory path collision.")
    return result


def read_exact(stream, length):
    value = stream.read(length)
    require(len(value) == length, "Mach-O file is truncated.")
    return value


def packed_version(value):
    return f"{value >> 16}.{(value >> 8) & 255}.{value & 255}"


def inspect_macho(stream, size):
    require(size >= 32, "Main executable is too small to be a 64-bit Mach-O.")
    header = read_exact(stream, 32)
    magic, cpu_type, cpu_subtype, file_type, ncmds, sizeofcmds, flags, reserved = struct.unpack("<8I", header)
    require(magic == 0xFEEDFACF, "Expected a thin little-endian 64-bit Mach-O, not a fat or simulator wrapper.")
    require(cpu_type == 0x0100000C, "Main executable must use the arm64 CPU architecture.")
    require(file_type == 2, "Main Mach-O file type must be MH_EXECUTE.")
    require(1 <= ncmds <= 4096 and 8 * ncmds <= sizeofcmds <= MAX_LOAD_COMMAND_BYTES,
            "Mach-O load-command count or size is invalid.")
    require(32 + sizeofcmds <= size, "Mach-O load commands exceed the file size.")
    commands = read_exact(stream, sizeofcmds)
    position = 0
    platform_found = False
    platform_commands = []
    code_signatures = []
    for _ in range(ncmds):
        require(position + 8 <= len(commands), "Truncated Mach-O load command.")
        command, command_size = struct.unpack_from("<2I", commands, position)
        require(command_size >= 8 and command_size % 8 == 0 and position + command_size <= len(commands),
                "Mach-O load-command size/alignment is invalid.")
        if command == 0x32:  # LC_BUILD_VERSION
            require(command_size >= 24, "Truncated LC_BUILD_VERSION.")
            platform, minimum, sdk, tools = struct.unpack_from("<4I", commands, position + 8)
            require(platform == 2, "Mach-O build platform is not physical-device iOS (platform 2).")
            require(24 + tools * 8 <= command_size, "LC_BUILD_VERSION tool records are truncated.")
            platform_found = True
            platform_commands.append({"command": "LC_BUILD_VERSION", "platform": 2,
                                      "minimum_os": packed_version(minimum), "sdk": packed_version(sdk)})
        elif command == 0x25:  # LC_VERSION_MIN_IPHONEOS
            require(command_size == 16, "Invalid LC_VERSION_MIN_IPHONEOS size.")
            minimum, sdk = struct.unpack_from("<2I", commands, position + 8)
            platform_found = True
            platform_commands.append({"command": "LC_VERSION_MIN_IPHONEOS", "platform": 2,
                                      "minimum_os": packed_version(minimum), "sdk": packed_version(sdk)})
        elif command in (0x24, 0x2F, 0x30):
            raise VerificationError("Mach-O contains a macOS/tvOS/watchOS minimum-version command.")
        elif command == 0x1D:  # LC_CODE_SIGNATURE; linker ad-hoc signatures may be present.
            require(command_size == 16, "Invalid LC_CODE_SIGNATURE size.")
            offset, length = struct.unpack_from("<2I", commands, position + 8)
            require(offset <= size and length <= size - offset, "Embedded code-signature range exceeds the executable.")
            code_signatures.append({"offset": offset, "size": length})
        position += command_size
    require(position == len(commands), "Mach-O load-command count does not match sizeofcmds.")
    require(platform_found, "Mach-O does not declare a supported physical-device iOS platform.")
    return {"architecture": "arm64", "cpu_subtype": cpu_subtype,
            "file_type": "MH_EXECUTE", "platform": "iOS", "platform_commands": platform_commands,
            "embedded_code_signature": bool(code_signatures), "code_signature_commands": code_signatures}


def verify(ipa_path):
    ipa_path = Path(ipa_path).resolve(strict=True)
    require(ipa_path.is_file(), "IPA path is not a regular file.")
    size = ipa_path.stat().st_size
    require(0 < size <= MAX_ARCHIVE_SIZE, "IPA size is outside the allowed range.")
    with zipfile.ZipFile(ipa_path) as archive:
        members = inspect_members(archive)
        info_path = APP_ROOT + "Info.plist"
        require(info_path in members and not members[info_path].is_dir(), "Payload/BridgeChat.app/Info.plist is missing.")
        require(members[info_path].file_size <= 1024 * 1024, "Info.plist is too large.")
        info = plistlib.loads(archive.read(info_path))
        require(isinstance(info, dict), "Info.plist root must be a dictionary.")
        platforms = info.get("CFBundleSupportedPlatforms")
        require(isinstance(platforms, list) and platforms and all(isinstance(p, str) for p in platforms)
                and "iPhoneOS" in platforms and all(p == "iPhoneOS" for p in platforms),
                "CFBundleSupportedPlatforms must identify iPhoneOS and must not identify a simulator.")
        require(info.get("DTPlatformName") == "iphoneos", "DTPlatformName must be iphoneos.")
        require(info.get("CFBundleIdentifier") == EXPECTED_BUNDLE_ID, "Unexpected app bundle identifier.")
        executable = info.get("CFBundleExecutable")
        require(isinstance(executable, str) and executable not in ("", ".", "..")
                and all(char not in executable for char in "/\\:")
                and all(ord(char) >= 32 for char in executable), "CFBundleExecutable is invalid.")
        executable_path = APP_ROOT + executable
        require(executable_path in members and not members[executable_path].is_dir(), "Main executable is missing.")
        executable_info = members[executable_path]
        mode = (executable_info.external_attr >> 16) & 0xFFFF
        require(mode & (stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH), "Main executable lost its Unix executable permission bits.")
        version, build = info.get("CFBundleShortVersionString"), info.get("CFBundleVersion")
        require(isinstance(version, str) and version and isinstance(build, str) and build,
                "Version and build must be nonempty strings in Info.plist.")
        with archive.open(executable_path) as stream:
            macho = inspect_macho(stream, executable_info.file_size)
        # Stream every member to check decompression, sizes and CRCs without extracting it.
        expanded = 0
        for name, member in members.items():
            if member.is_dir():
                continue
            actual = 0
            with archive.open(name) as stream:
                while chunk := stream.read(256 * 1024):
                    actual += len(chunk)
                    expanded += len(chunk)
                    require(actual <= member.file_size and expanded <= MAX_EXPANDED_SIZE,
                            "Actual decompressed size exceeds the declared size or global limit.")
            require(actual == member.file_size, "ZIP member actual length does not match its directory entry.")
    digest = hashlib.sha256()
    with ipa_path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            digest.update(chunk)
    return {"ok": True, "ipa": str(ipa_path), "size": size, "sha256": digest.hexdigest(),
            "app_path": APP_ROOT.rstrip("/"), "bundle_id": EXPECTED_BUNDLE_ID,
            "version": version, "build": build, "executable": executable,
            "platform": "iPhoneOS", "architecture": "arm64", "executable_permission": True,
            "app_signature_directory": False, "embedded_provisioning_profile": False,
            "macho": macho, "zip_crc_verified": True,
            "validation_scope": "Package and Mach-O structure only; not a launch, signing, or installability test."}


def main():
    parser = argparse.ArgumentParser(description="Verify a real unsigned BridgeChat device IPA before publishing it.")
    parser.add_argument("ipa", type=Path)
    args = parser.parse_args()
    try:
        result = verify(args.ipa)
    except (ValueError, OSError, zipfile.BadZipFile, RuntimeError, EOFError, struct.error, NotImplementedError) as error:
        print(json.dumps({"ok": False, "error": str(error)}, ensure_ascii=True), file=sys.stderr)
        return 1
    print(json.dumps(result, ensure_ascii=True, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
