#!/usr/bin/env python3
"""D-40: the Google Play edition must NOT contain the video downloader (Play does not allow downloading from
YouTube / Facebook). The downloader is only in MICBOL Player Plus, which is shared outside Google Play.

Usage:  python tool/check_no_downloader.py <play.apk | play.aab>             (fails if any part is found)
        python tool/check_no_downloader.py --expect <plus.apk>                (fails if it is missing)

Looks for: the yt-dlp / Python / ffmpeg native files, the youtubedl-android classes, and the downloader's Dart code
(its channel name) in the app's compiled Dart. Standard library only.
"""
import sys
import zipfile

if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')

NATIVE = ('libpython.zip.so', 'libpython.so', 'libffmpeg.zip.so', 'libqjs.so')
CLASS_MARK = b'youtubedl_android'
DART_MARKS = (b'com.micbol.player/downloader', b'com.micbol.player/shared_links')


def main(argv):
    expect = '--expect' in argv
    files = [a for a in argv if a != '--expect']
    if len(files) != 1:
        print(__doc__)
        return 2
    found = []
    with zipfile.ZipFile(files[0]) as z:
        for name in z.namelist():
            base = name.rsplit('/', 1)[-1]
            if base in NATIVE:
                found.append(name)
            elif base.endswith('.dex'):
                if CLASS_MARK in z.read(name):
                    found.append(name + ' (youtubedl-android classes)')
            elif base == 'libapp.so':
                data = z.read(name)
                if any(m in data for m in DART_MARKS):
                    found.append(name + ' (downloader screens)')
    if expect:
        if not found:
            print('ERROR: the Plus APK has no downloader inside')
            return 1
        print('ok      the downloader is inside (%d parts)' % len(found))
        return 0
    if found:
        print('ERROR: the Google Play edition contains the downloader:')
        for f in found:
            print('  ' + f)
        return 1
    print('ok      no downloader in the Google Play edition')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
