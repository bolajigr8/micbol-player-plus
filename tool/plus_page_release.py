#!/usr/bin/env python3
"""Writes a Plus release (version, sizes, SHA-256) into the RELEASE block of landing/plus/index.html (D-40/D-41).

Usage:  python tool/plus_page_release.py <version> <arm64.apk> <arm32.apk>
Standard library only. The download links point to GitHub's "latest" release, so only the numbers change.
"""
import hashlib
import os
import re
import sys

if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')

PAGE = os.path.join(os.path.dirname(__file__), '..', 'landing', 'plus', 'index.html')
BASE = 'https://github.com/bolajigr8/micbol-player-plus/releases/latest/download/'


def info(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return f'{os.path.getsize(path) / 1e6:.0f} MB', h.hexdigest()


def main(argv):
    if len(argv) != 4:
        print(__doc__)
        return 2
    version, arm64, arm32 = argv[1:]
    s64, h64 = info(arm64)
    s32, h32 = info(arm32)
    block = (
        "  const RELEASE = {\n"
        f"    version: '{version}',\n"
        "    files: [\n"
        f"      {{ label: 'Most phones (64-bit)', abi: 'arm64-v8a', url: '{BASE}MICBOL-Player-Plus-arm64.apk', "
        f"size: '{s64}', sha256: '{h64}' }},\n"
        f"      {{ label: 'Older phones (32-bit)', abi: 'armeabi-v7a', url: '{BASE}MICBOL-Player-Plus-arm32.apk', "
        f"size: '{s32}', sha256: '{h32}' }},\n"
        "    ],\n"
        "  };"
    )
    with open(PAGE, encoding='utf-8', newline='') as f:
        page = f.read()
    new, n = re.subn(r'  const RELEASE = \{.*?\n  \};', lambda _: block, page, count=1, flags=re.S)
    if n != 1:
        print('RELEASE block not found in landing/plus/index.html')
        return 1
    with open(PAGE, 'w', encoding='utf-8', newline='') as f:
        f.write(new)
    print(f'ok      download page: {version} · arm64 {s64} · arm32 {s32}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
