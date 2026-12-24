# MICBOL Player Plus

A music and video player for Android with an audio cutter, notes turned into audio, and a downloader that saves
videos or just the sound from many sites. Works offline, no account, collects nothing.

**Download the app:** https://micbolplayerplus.micbol.org (or the [Releases](../../releases) page).
Check the file with the SHA-256 shown there. Official APKs are signed with the certificate
`91:8C:DC:AB:70:6F:AC:3D:C2:62:43:B7:A4:26:52:4C:8F:1A:93:FC:01:89:57:60:93:27:89:0E:2F:4C:7B:02` (SHA-256).

## Source code

This repository is the complete source code of MICBOL Player Plus, published under the
**GNU General Public License, version 3** ([LICENSE](LICENSE)). Each release has a matching commit here.

Built with Flutter, media_kit (libmpv), audio_service, drift, sherpa-onnx, and
[youtubedl-android](https://github.com/yausername/youtubedl-android) (yt-dlp, Python, FFmpeg — GPL-3.0).

### Build it yourself

Requirements: Flutter 3.47 (Dart 3.13), Android SDK 37, Java 17+.

```bash
flutter pub get
flutter build apk --release --flavor plus --split-per-abi
# → build/app/outputs/flutter-apk/app-arm64-v8a-plus-release.apk (most phones)
```

Without your own signing key the APK is signed with the Android debug key (fine for your own phone).
To sign with your own key, create `android/key-plus.properties` with `storeFile`, `storePassword`, `keyAlias`,
`keyPassword` (see `tool/make_plus_key.sh`). Your build can't update the official app (different key) — that is
how Android protects users.

Tests: `flutter test` · checks: `bash tool/verify.sh`.

## Please

Download only what you may keep: your own videos, videos that are free to share, or with the owner's permission.
Respect the rules of each site.

Contact: micboltech@gmail.com
