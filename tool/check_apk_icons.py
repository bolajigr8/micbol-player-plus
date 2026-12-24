#!/usr/bin/env python3
"""The notification's icons must be inside the release APK.

audio_service finds them by NAME, so the release build thinks they are unused and removes them. Then Android gets no
notification, the background service never starts, and the phone closes the app while it plays (phone test round 2).
They are protected in android/app/src/main/res/raw/keep.xml.

Usage: python tool/check_apk_icons.py <app-release.apk or .aab>
"""
import sys
import zipfile

ICONS = ["ic_stat_player", "ic_notif_replay_10", "ic_notif_forward_30", "ic_notif_forward_10"] + [
    "audio_service_" + n
    for n in ("pause", "play_arrow", "skip_next", "skip_previous", "stop", "fast_forward", "fast_rewind")
]

with zipfile.ZipFile(sys.argv[1]) as apk:
    # APK: resources.arsc · Play bundle (.aab): base/resources.pb
    table = apk.read("resources.arsc" if "resources.arsc" in apk.namelist() else "base/resources.pb")

missing = [n for n in ICONS if n.encode() not in table and n.encode("utf-16-le") not in table]
for n in ICONS:
    print(("MISSING " if n in missing else "ok      ") + n)
if missing:
    print("ERROR: notification icons are missing from the APK: " + ", ".join(missing))
sys.exit(1 if missing else 0)
