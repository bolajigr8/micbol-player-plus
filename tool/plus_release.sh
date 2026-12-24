#!/usr/bin/env bash
# Releases a new MICBOL Player Plus (D-40) — run it in Git Bash after the Plus key exists (tool/make_plus_key.sh):
#
#     bash tool/plus_release.sh
#
#  1. checks: the Plus key is set up (only that the file is there — it is never read here), code committed, all tests
#  2. builds the Plus APKs (one per phone type) signed with the Plus key, and checks them (icons, 16 KB, downloader
#     inside, signed with the Plus key — never the debug key)
#  3. publishes the matching source code to the public repo (tool/publish_plus_source.sh, GPL-3.0)
#  4. makes a GitHub release on bolajigr8/micbol-player-plus with the APKs (the download page links to "latest")
#  5. writes version, sizes and SHA-256 into landing/plus/index.html (commit + merge it so Vercel shows them)
# Before a new version: raise "version:" in pubspec.yaml (e.g. 1.0.1+2) — Android only installs a higher version.
set -euo pipefail

cd "$(dirname "$0")/.."
REPO="bolajigr8/micbol-player-plus"
OUT="build/app/outputs/flutter-apk"
DIST="build/plus-release"

if [ ! -f android/key-plus.properties ]; then
  echo "No Plus key yet: run  bash tool/make_plus_key.sh  first."
  exit 1
fi
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "Commit your changes first (the public source must match the APK)."
  exit 1
fi
command -v gh >/dev/null || { echo "GitHub CLI (gh) is needed: https://cli.github.com, then gh auth login"; exit 1; }
VERSION="$(grep -E '^version:' pubspec.yaml | sed 's/version:[ \t]*//; s/+.*//' | tr -d '\r')"
TAG="v$VERSION"
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "Release $TAG already exists. Raise the version in pubspec.yaml first."
  exit 1
fi

echo "== MICBOL Player Plus $VERSION — checks"
bash tool/verify.sh

echo "== Building the Plus APKs"
flutter build apk --release --flavor plus --split-per-abi
ARM64="$OUT/app-arm64-v8a-plus-release.apk"
ARM32="$OUT/app-armeabi-v7a-plus-release.apk"
python tool/check_apk_icons.py "$ARM64"
python tool/check_16kb.py --packed-ok "$ARM64"
python tool/check_no_downloader.py --expect "$ARM64"

# Signed with the Plus key, not the debug key?
APKSIGNER="$(ls "${LOCALAPPDATA:-$HOME/AppData/Local}"/Android/Sdk/build-tools/*/apksigner.bat 2>/dev/null | sort -V | tail -1 || true)"
if [ -n "$APKSIGNER" ]; then
  CERTS="$(cmd //c "$(cygpath -w "$APKSIGNER")" verify --print-certs "$(cygpath -w "$ARM64")")"
  if ! grep -q "CN=MICBOL Player Plus" <<<"$CERTS"; then
    echo "The APK is NOT signed with the Plus key (debug key?). Stopping — never share this file."
    exit 1
  fi
  FINGERPRINT="$(grep -m1 "SHA-256 digest" <<<"$CERTS" | sed 's/.*: //')"
  echo "ok      signed with the Plus key ($FINGERPRINT)"
fi

mkdir -p "$DIST"
cp "$ARM64" "$DIST/MICBOL-Player-Plus-arm64.apk"
cp "$ARM32" "$DIST/MICBOL-Player-Plus-arm32.apk"

echo "== Public source code"
bash tool/publish_plus_source.sh

echo "== GitHub release $TAG"
NOTES="MICBOL Player Plus $VERSION

Most phones: MICBOL-Player-Plus-arm64.apk · older phones: MICBOL-Player-Plus-arm32.apk
SHA-256:
- arm64: $(sha256sum "$DIST/MICBOL-Player-Plus-arm64.apk" | cut -d' ' -f1)
- arm32: $(sha256sum "$DIST/MICBOL-Player-Plus-arm32.apk" | cut -d' ' -f1)
${FINGERPRINT:+Signing certificate SHA-256: $FINGERPRINT}

Install: open the file on your phone, allow installing from your browser, tap Install. Updates install over the old app.
Source code: this repository (GPL-3.0)."
gh release create "$TAG" --repo "$REPO" --title "MICBOL Player Plus $VERSION" --notes "$NOTES" --latest \
  "$DIST/MICBOL-Player-Plus-arm64.apk" "$DIST/MICBOL-Player-Plus-arm32.apk"

echo "== Download page"
python tool/plus_page_release.py "$VERSION" "$DIST/MICBOL-Player-Plus-arm64.apk" "$DIST/MICBOL-Player-Plus-arm32.apk"
echo
echo "Done: https://github.com/$REPO/releases/tag/$TAG"
echo "Next: commit landing/plus/index.html and merge it — Vercel then shows the new version, sizes and SHA-256."
