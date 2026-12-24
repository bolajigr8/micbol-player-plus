#!/usr/bin/env bash
# Makes the signing key for MICBOL Player PLUS (D-40, shared outside Google Play) — run it ONCE, yourself (Michael),
# in Git Bash:
#
#     bash tool/make_plus_key.sh
#
# This is NOT the Google Play upload key (tool/make_upload_key.sh): Plus has its own key, so it is never tied to the
# Play app.
#
# It asks for one password (typed twice, nothing shows on screen), then writes:
#   ~/micbol-keys/micbol-plus.jks     the key (OUTSIDE the project, never in git)
#   android/key-plus.properties       where the key is + its password, for the release build (git-ignored)
# and prints the key's SHA-256 fingerprint (not secret) — it goes on the Plus page so people can check the app.
#
# Afterwards: copy ~/micbol-keys/micbol-plus.jks AND the password to two safe places (e.g. a USB stick and your
# password manager). IMPORTANT: there is no reset. If the key is lost, people must uninstall Plus to get updates.
# Claude never reads or prints the key, the password or key-plus.properties (CLAUDE.md rule 2).
set -euo pipefail

cd "$(dirname "$0")/.."
PROPS="android/key-plus.properties"
DIR="$HOME/micbol-keys"
KEY="$DIR/micbol-plus.jks"

if [ -f "$PROPS" ]; then
  echo "android/key-plus.properties already exists — the Plus key is set up. Nothing changed."
  exit 1
fi
if [ -f "$KEY" ]; then
  echo "$KEY already exists. A new key would stop updates for everyone who has Plus. Nothing changed."
  exit 1
fi

# keytool comes with Java; Android Studio carries its own copy.
KEYTOOL="$(command -v keytool || true)"
for candidate in "${JAVA_HOME:-}/bin/keytool" "/c/Program Files/Android/Android Studio/jbr/bin/keytool.exe"; do
  if [ -z "$KEYTOOL" ] && [ -x "$candidate" ]; then KEYTOOL="$candidate"; fi
done
if [ -z "$KEYTOOL" ]; then
  echo "keytool not found. Install Android Studio or set JAVA_HOME, then run this again."
  exit 1
fi

echo "Choose a password for the Plus key (at least 8 characters). Nothing shows while you type."
read -r -s -p "Password: " P1; echo
read -r -s -p "Same password again: " P2; echo
if [ "$P1" != "$P2" ]; then echo "The two passwords are different. Nothing changed."; exit 1; fi
if [ "${#P1}" -lt 8 ]; then echo "Please use at least 8 characters. Nothing changed."; exit 1; fi

mkdir -p "$DIR"
export MICBOL_KEY_PASS="$P1"
unset P1 P2
"$KEYTOOL" -genkeypair -v -keystore "$KEY" -storetype PKCS12 -alias plus -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "CN=MICBOL Player Plus, O=MICBOL, C=NG" -storepass:env MICBOL_KEY_PASS -keypass:env MICBOL_KEY_PASS >/dev/null

# Gradle on Windows wants C:/... paths.
KEY_PATH="$KEY"
if command -v cygpath >/dev/null 2>&1; then KEY_PATH="$(cygpath -m "$KEY")"; fi
umask 077
{
  echo "storeFile=$KEY_PATH"
  echo "storePassword=$MICBOL_KEY_PASS"
  echo "keyAlias=plus"
  echo "keyPassword=$MICBOL_KEY_PASS"
} > "$PROPS"

echo
echo "Plus key made: $KEY"
echo "Its SHA-256 fingerprint (not secret — tell Claude, it goes on the Plus page):"
"$KEYTOOL" -list -v -keystore "$KEY" -storepass:env MICBOL_KEY_PASS | grep -i "SHA256:" || true
unset MICBOL_KEY_PASS
echo
echo "NOW: copy $KEY and your password to two safe places. Then: bash tool/plus_release.sh"
