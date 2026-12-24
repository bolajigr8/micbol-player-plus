#!/usr/bin/env bash
# Builds the signed bundle (AAB) to upload to Google Play:
#
#     bash tool/build_play.sh
#
# 1. checks the upload key is set up (android/key.properties — only that the file is there; it is never read here)
# 2. runs all checks (tool/verify.sh)
# 3. builds the AAB with the upload key  →  build/app/outputs/bundle/playRelease/app-play-release.aab
#    (the Google Play edition, D-40: never the "plus" edition with the downloader)
# 4. 16 KB page-size check on the AAB, size and SHA-256 of the file (write it in the release notes / session log)
set -euo pipefail

cd "$(dirname "$0")/.."
AAB="build/app/outputs/bundle/playRelease/app-play-release.aab"

if [ ! -f android/key.properties ]; then
  echo "No upload key yet: run  bash tool/make_upload_key.sh  first (docs/PLAY_RELEASE.md)."
  exit 1
fi

VERSION="$(grep -E '^version:' pubspec.yaml | sed 's/version:[ \t]*//' | tr -d '\r')"
echo "== MICBOL Player $VERSION — checks"
bash tool/verify.sh

echo "== Building the Play bundle"
flutter build appbundle --release --flavor play

echo "== 16 KB page-size check"
python tool/check_apk_icons.py "$AAB"
python tool/check_16kb.py "$AAB"
python tool/check_no_downloader.py "$AAB"

SIZE="$(du -h "$AAB" | cut -f1)"
SUM="$(sha256sum "$AAB" | cut -d' ' -f1)"
echo
echo "Ready to upload: $AAB"
echo "  version  $VERSION"
echo "  size     $SIZE"
echo "  sha-256  $SUM"
echo "Next: install the release on the phone (bash tool/verify.sh --apk → build/app/outputs/flutter-apk/app-play-release.apk),"
echo "run the checklists in docs/TESTING.md, then upload the AAB in Play Console (Internal testing first)."
