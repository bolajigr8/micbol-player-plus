#!/usr/bin/env bash
# Creates test audio/video files in test_media/ with the PC's ffmpeg (docs/TESTING.md).
# Everything is generated (tones, noise, colour bars): no real songs, nothing copyrighted.
# Usage: bash tool/make_test_media.sh          (skips files that already exist)
#        bash tool/make_test_media.sh --force  (makes them again)
# Copy the folder to the phone, e.g.:  adb push test_media /sdcard/Download/test_media
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/test_media"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ffmpeg is not installed or not on PATH (see docs/TOOLS.md)."; exit 1
fi
mkdir -p "$OUT"

made=0; skipped=0; failed=0
# make <file name> <ffmpeg arguments…>
make() {
  local name="$1"; shift
  if [ -f "$OUT/$name" ] && [ $FORCE -eq 0 ]; then skipped=$((skipped+1)); return; fi
  printf '… %-34s' "$name"
  if ffmpeg -hide_banner -loglevel error -y "$@" "$OUT/$name"; then
    echo " ok"; made=$((made+1))
  else
    echo " FAILED"; failed=$((failed+1))
  fi
}

TONE="sine=frequency=440:sample_rate=44100"
# A tone that changes every second, so cuts are easy to hear and see on the waveform.
STEPS="aevalsrc=0.4*sin(2*PI*(330+110*mod(floor(t)\,4))*t):s=44100"
META=(-metadata title="MICBOL test tone" -metadata artist="MICBOL Test" -metadata album="Test media")

# ── audio, 30 seconds, every common format
make tone_30s.mp3   -f lavfi -i "$STEPS" -t 30 "${META[@]}" -c:a libmp3lame -b:a 128k
make tone_30s.m4a   -f lavfi -i "$STEPS" -t 30 "${META[@]}" -c:a aac -b:a 128k
make tone_30s.flac  -f lavfi -i "$STEPS" -t 30 "${META[@]}" -c:a flac
make tone_30s.wav   -f lavfi -i "$STEPS" -t 30 -c:a pcm_s16le
make tone_30s.ogg   -f lavfi -i "$STEPS" -t 30 "${META[@]}" -c:a libvorbis -q:a 4
make tone_30s.opus  -f lavfi -i "$STEPS" -t 30 "${META[@]}" -c:a libopus -b:a 64k
make tone_30s_stereo_48k.m4a -f lavfi -i "sine=frequency=440:sample_rate=48000" -f lavfi -i "sine=frequency=660:sample_rate=48000" \
  -filter_complex "[0][1]amerge=inputs=2" -t 30 -c:a aac -b:a 160k
# WhatsApp voice notes are Opus in an .ogg file, mono, low bitrate
make voice_note_whatsapp.ogg -f lavfi -i "$STEPS" -t 45 -ac 1 -c:a libopus -b:a 16k -application voip

# ── edge cases
make silence_with_gaps.m4a -f lavfi -i "$TONE" -af "volume=enable='between(mod(t,10),5,10)':volume=0" -t 60 -c:a aac -b:a 96k
make very_short_1s.mp3     -f lavfi -i "$TONE" -t 1 -c:a libmp3lame -b:a 128k
make quiet_recording.m4a   -f lavfi -i "$STEPS" -af "volume=0.05" -t 30 -c:a aac -b:a 96k
make noisy_recording.m4a   -f lavfi -i "$STEPS" -f lavfi -i "anoisesrc=color=pink:amplitude=0.15:sample_rate=44100" \
  -filter_complex "[0][1]amix=inputs=2" -t 30 -c:a aac -b:a 128k
make "name with spaces & symbols (1).mp3" -f lavfi -i "$TONE" -t 10 -c:a libmp3lame -b:a 128k
printf 'this is not audio' > "$OUT/broken_file.mp3"

# ── long files (2 hours, low bitrate so they stay small) — waveform + seek + export speed tests
make long_2h.m4a -f lavfi -i "$STEPS" -t 7200 -ac 1 -c:a aac -b:a 32k
make long_2h.mp3 -f lavfi -i "$STEPS" -t 7200 -ac 1 -c:a libmp3lame -b:a 32k

# ── video
BARS="testsrc2=size=640x360:rate=25"
make video_30s.mp4  -f lavfi -i "$BARS" -f lavfi -i "$STEPS" -t 30 -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac -shortest
make video_30s.mkv  -f lavfi -i "$BARS" -f lavfi -i "$STEPS" -t 30 -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a libvorbis -shortest
make video_30s.webm -f lavfi -i "$BARS" -f lavfi -i "$STEPS" -t 30 -c:v libvpx-vp9 -b:v 300k -c:a libopus -shortest
make video_30s.3gp  -f lavfi -i "testsrc2=size=176x144:rate=15" -f lavfi -i "$STEPS" -t 30 -c:v h263 -c:a aac -ar 8000 -ac 1 -b:a 12k -shortest
make video_30s.avi  -f lavfi -i "$BARS" -f lavfi -i "$STEPS" -t 30 -c:v mpeg4 -q:v 5 -c:a libmp3lame -shortest
make video_portrait.mp4 -f lavfi -i "testsrc2=size=360x640:rate=25" -f lavfi -i "$STEPS" -t 20 -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac -shortest
make video_hevc_1080p.mp4 -f lavfi -i "testsrc2=size=1920x1080:rate=30" -f lavfi -i "$STEPS" -t 15 -c:v libx265 -x265-params log-level=error -preset fast -pix_fmt yuv420p -tag:v hvc1 -c:a aac -shortest

# subtitles next to the mp4 (same name → should load automatically)
if [ ! -f "$OUT/video_30s.srt" ] || [ $FORCE -eq 1 ]; then
  {
    printf '1\r\n00:00:01,000 --> 00:00:04,000\r\nHello! This is the first subtitle.\r\n\r\n'
    printf '2\r\n00:00:05,000 --> 00:00:09,000\r\nỌ̀rọ̀ Yorùbá, Igbo: ụ́, Hausa: ƙ — special letters test.\r\n\r\n'
    printf '3\r\n00:00:10,000 --> 00:00:14,000\r\nThe last subtitle.\r\n'
  } > "$OUT/video_30s.srt"
  echo "… video_30s.srt                       ok"; made=$((made+1))
fi

echo
echo "made $made, skipped $skipped (already there), failed $failed → $OUT"
[ $failed -eq 0 ]
