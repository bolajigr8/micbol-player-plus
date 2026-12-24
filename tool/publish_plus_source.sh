#!/usr/bin/env bash
# Publishes the source code of MICBOL Player Plus to the PUBLIC repo (GPL-3.0, D-40):
#
#     bash tool/publish_plus_source.sh            (tool/plus_release.sh runs it for every release)
#
# Takes the committed code (git HEAD — so the source matches the APK built from it), leaves out the private working
# notes (docs/, CLAUDE.md, .claude/, reports/, research_notes/, landing/), adds LICENSE + README from
# tool/plus-public/, and pushes it as one commit to https://github.com/bolajigr8/micbol-player-plus (branch main).
# The private repo and its history stay private.
set -euo pipefail

cd "$(dirname "$0")/.."
PUBLIC="https://github.com/bolajigr8/micbol-player-plus.git"
WORK="build/plus-source"
EXCLUDE='^(docs/|CLAUDE\.md$|\.claude/|reports/|research_notes/|landing/|README\.md$)'

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "Commit your changes first: the published source must be exactly the code of the release."
  exit 1
fi
COMMIT="$(git rev-parse --short HEAD)"
VERSION="$(grep -E '^version:' pubspec.yaml | sed 's/version:[ \t]*//' | tr -d '\r')"

# A fresh copy of the public repo (or a new one if it is still empty).
if [ -d "$WORK" ]; then
  # Our own temporary folder from an earlier run: start clean.
  rm -r -- "$WORK"
fi
mkdir -p "$WORK"
if git ls-remote --exit-code --heads "$PUBLIC" main >/dev/null 2>&1; then
  git clone --quiet --depth 1 "$PUBLIC" "$WORK"
else
  git -C "$WORK" init --quiet -b main
  git -C "$WORK" remote add origin "$PUBLIC"
fi

# Replace everything but .git with the current code.
find "$WORK" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -r -- {} +
git ls-files -z | grep -zvE "$EXCLUDE" | tar --null -T - -cf - | tar -xf - -C "$WORK"
cp tool/plus-public/LICENSE tool/plus-public/README.md "$WORK/"

cd "$WORK"
git add -A
if git diff --cached --quiet; then
  echo "The public source is already up to date ($COMMIT)."
  exit 0
fi
git -c user.name="MICBOL" -c user.email="micboltech@gmail.com" commit --quiet \
  -m "MICBOL Player Plus $VERSION — source (from $COMMIT)"
git push --quiet origin main
echo "Public source updated: https://github.com/bolajigr8/micbol-player-plus (version $VERSION, from $COMMIT)"
