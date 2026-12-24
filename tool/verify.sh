#!/usr/bin/env bash
# MICBOL Player — run every check and print a pass/fail table (adapted from ReadIn's tool/verify.sh).
# Usage (Git Bash, from anywhere):
#   bash tool/verify.sh            # pub get, analyze, tests, static audit
#   bash tool/verify.sh --apk      # + release APK build + 16 KB page-size check (slow the first time)
#   bash tool/verify.sh --plus     # + MICBOL Player Plus APKs (downloader, D-40; shared outside Google Play)
# It never stops at the first failure. Full logs: tool/.verify-logs/ (git-ignored).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="$ROOT/tool/.verify-logs"
mkdir -p "$LOGS"
APK=0
PLUS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --apk) APK=1 ;;
    --plus) PLUS=1 ;;
    *) echo "unknown option: $1"; exit 2 ;;
  esac
  shift
done

ROWS=()
FAILED=0

# Best-effort test count from a log.
count_tests() {
  local log="$1" n
  n=$(grep -oE '\+[0-9]+(: All tests passed| ~[0-9]+: All tests passed)' "$log" | tail -1 | grep -oE '^\+[0-9]+' | tr -d '+')
  echo "${n:--}"
}

# run <name> <command…>  — runs in the project root, logs to $LOGS/<name>.log
run() {
  local name="$1"; shift
  local log="$LOGS/${name//[^A-Za-z0-9_.-]/_}.log"
  printf '… %-24s' "$name"
  ( cd "$ROOT" && "$@" ) >"$log" 2>&1
  local code=$?
  local tests
  tests=$(count_tests "$log")
  if [ $code -eq 0 ]; then
    echo " PASS"
    ROWS+=("$(printf '%-24s | PASS   | %-6s |' "$name" "$tests")")
  else
    FAILED=1
    local first
    first=$(grep -m1 -iE 'error|fail|✗|issue|exception' "$log" | tr -d '\r' | cut -c1-110)
    echo " FAIL  (log: tool/.verify-logs/$(basename "$log"))"
    ROWS+=("$(printf '%-24s | FAIL   | %-6s | %s' "$name" "$tests" "${first:-exit code $code}")")
  fi
}

# Python is "python" on Windows and usually "python3" elsewhere.
PY=python
command -v python >/dev/null 2>&1 || PY=python3

run "pub get"        flutter pub get
run "analyze"        flutter analyze
run "flutter test"   flutter test
run "audit_dart"     "$PY" tool/audit_dart.py .

if [ $APK -eq 1 ]; then
  # "Does it build" check. Until S8 the release build is signed with the DEBUG key
  # (android/app/build.gradle.kts) — never give that APK to users.
  # The Google Play edition (the default flavor, D-40).
  PLAY_APK=build/app/outputs/flutter-apk/app-play-release.apk
  run "release APK"  flutter build apk --release --flavor play
  run "player icons" "$PY" tool/check_apk_icons.py "$PLAY_APK"
  run "16 KB check"  "$PY" tool/check_16kb.py "$PLAY_APK"
  run "no downloader" "$PY" tool/check_no_downloader.py "$PLAY_APK"
fi

if [ $PLUS -eq 1 ]; then
  # MICBOL Player Plus: one APK per phone type (smaller downloads for the landing page).
  run "plus APKs"    flutter build apk --release --flavor plus --split-per-abi
  run "plus icons"   "$PY" tool/check_apk_icons.py build/app/outputs/flutter-apk/app-armeabi-v7a-plus-release.apk
  run "plus 16 KB"   "$PY" tool/check_16kb.py --packed-ok build/app/outputs/flutter-apk/app-arm64-v8a-plus-release.apk
  run "plus has it"  "$PY" tool/check_no_downloader.py --expect build/app/outputs/flutter-apk/app-arm64-v8a-plus-release.apk
fi

echo
printf '%-24s | %-6s | %-6s | %s\n' "check" "result" "tests" "first error line"
printf -- '-------------------------+--------+--------+------------------------\n'
for r in "${ROWS[@]}"; do echo "$r"; done
echo
if [ $FAILED -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED — see tool/.verify-logs/"; fi
exit $FAILED
