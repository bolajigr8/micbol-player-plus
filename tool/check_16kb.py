#!/usr/bin/env python3
"""16 KB page-size check for Google Play (docs/PLAY_RELEASE.md). Standard library only.

Usage:  python tool/check_16kb.py [--packed-ok] <file.apk | file.aab> [more files…]

--packed-ok (Plus edition, D-40): problems inside a packed archive are listed as notes, not failures — the app
checks the phone's page size and downloads without ffmpeg on a 16 KB phone.

For every native library (*.so) of the 64-bit ABIs (arm64-v8a, x86_64) it checks:
  1. ELF: every LOAD segment is aligned to at least 16 KB (p_align >= 0x4000).
  2. APK only: libraries stored uncompressed start at a 16 KB boundary inside the zip.
  3. A packed archive with a .so name (Plus edition): the libraries inside it, as in 1.
Exit code 0 = all good, 1 = problem found (each problem is listed), 2 = bad usage.
"""
import io
import struct
import sys
import zipfile

PAGE = 16 * 1024
ABIS_64 = ('arm64-v8a', 'x86_64')

if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')


def load_alignments(data: bytes):
    """Returns the p_align of every PT_LOAD segment, or raises ValueError if not a 64-bit ELF."""
    if data[:4] != b'\x7fELF':
        raise ValueError('not an ELF file')
    if data[4] != 2:
        raise ValueError('not a 64-bit ELF file')
    endian = '<' if data[5] == 1 else '>'
    e_phoff = struct.unpack_from(endian + 'Q', data, 0x20)[0]
    e_phentsize, e_phnum = struct.unpack_from(endian + 'HH', data, 0x36)
    aligns = []
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        p_type = struct.unpack_from(endian + 'I', data, off)[0]
        if p_type == 1:  # PT_LOAD
            aligns.append(struct.unpack_from(endian + 'Q', data, off + 0x30)[0])
    return aligns


def data_offset(zf: zipfile.ZipFile, info: zipfile.ZipInfo) -> int:
    """Offset of the file's data inside the zip (after its local header)."""
    zf.fp.seek(info.header_offset)
    header = zf.fp.read(30)
    name_len, extra_len = struct.unpack('<HH', header[26:30])
    return info.header_offset + 30 + name_len + extra_len


def check_packed(name: str, data: bytes) -> list:
    problems = []
    with zipfile.ZipFile(io.BytesIO(data)) as inner:
        for info in inner.infolist():
            base = info.filename.rsplit('/', 1)[-1]
            if not (base.endswith('.so') or '.so.' in base) or info.is_dir():
                continue
            body = inner.read(info)
            if body[:4] != b'\x7fELF':
                continue  # a link or text file
            try:
                bad = [a for a in load_alignments(body) if a < PAGE]
            except ValueError as e:
                problems.append(f'{name} › {info.filename}: {e}')
                continue
            if bad:
                problems.append(f'{name} › {info.filename}: LOAD segment aligned to {min(bad)} bytes (needs {PAGE})')
    return problems


def check(path: str) -> list:
    problems = []
    checked = 0
    is_apk = path.lower().endswith('.apk')
    with zipfile.ZipFile(path) as zf:
        for info in zf.infolist():
            name = info.filename
            if not name.endswith('.so') or not any(f'lib/{abi}/' in name for abi in ABIS_64):
                continue
            checked += 1
            data = zf.read(info)
            if data[:2] == b'PK':
                # A packed archive named .so (youtubedl-android's libpython.zip.so / libffmpeg.zip.so in the Plus
                # edition, D-40): unpacked on the phone, so check the libraries inside it.
                problems += check_packed(name, data)
                continue
            try:
                aligns = load_alignments(data)
            except ValueError as e:
                problems.append(f'{name}: {e}')
                continue
            bad = [a for a in aligns if a < PAGE]
            if bad:
                problems.append(f'{name}: LOAD segment aligned to {min(bad)} bytes (needs {PAGE})')
            if is_apk and info.compress_type == zipfile.ZIP_STORED:
                off = data_offset(zf, info)
                if off % PAGE:
                    problems.append(f'{name}: stored at zip offset {off}, not on a 16 KB boundary (zipalign -P 16)')
    if checked == 0:
        problems.append('no 64-bit native libraries found — is this the right file?')
    print(f'{path}: checked {checked} native libraries')
    return problems


def main(argv):
    packed_ok = '--packed-ok' in argv
    paths = [a for a in argv[1:] if a != '--packed-ok']
    if not paths:
        print(__doc__)
        return 2
    all_problems = []
    for path in paths:
        all_problems += check(path)
    if packed_ok:
        for p in [p for p in all_problems if ' › ' in p]:
            print('note', p)
        all_problems = [p for p in all_problems if ' › ' not in p]
    for p in all_problems:
        print('✗', p)
    print('16 KB CHECK PASSED' if not all_problems else f'16 KB CHECK FAILED — {len(all_problems)} problem(s)')
    return 1 if all_problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
