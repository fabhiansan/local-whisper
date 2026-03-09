#!/bin/bash
# Generate test audio files for STT Local transcription testing.
# Creates short audio clips in various formats using macOS TTS.
#
# Usage: ./scripts/generate_test_audio.sh [output_dir]
#
# Requirements: macOS with `say` and `afconvert` commands

set -euo pipefail

OUTPUT_DIR="${1:-/tmp/stt-local-test-audio}"
mkdir -p "$OUTPUT_DIR"

TEXT_EN="Hello, this is a test of the speech to text transcription system."
TEXT_ID="Halo, ini adalah percobaan sistem transkripsi ucapan ke teks."

echo "=== Generating test audio files in $OUTPUT_DIR ==="

# 1. Short WAV (English) ~3 seconds
echo "[1/6] Generating short WAV (English)..."
say -o "$OUTPUT_DIR/test_short_en.aiff" "$TEXT_EN"
afconvert "$OUTPUT_DIR/test_short_en.aiff" "$OUTPUT_DIR/test_short_en.wav" -d LEI16 -f WAVE
rm "$OUTPUT_DIR/test_short_en.aiff"
echo "  -> test_short_en.wav"

# 2. Short WAV (Indonesian voice if available, otherwise default)
echo "[2/6] Generating short WAV (Indonesian text)..."
say -o "$OUTPUT_DIR/test_short_id.aiff" "$TEXT_ID"
afconvert "$OUTPUT_DIR/test_short_id.aiff" "$OUTPUT_DIR/test_short_id.wav" -d LEI16 -f WAVE
rm "$OUTPUT_DIR/test_short_id.aiff"
echo "  -> test_short_id.wav"

# 3. M4A format (AAC in MPEG-4 container)
echo "[3/6] Generating M4A..."
say -o "$OUTPUT_DIR/test_short.aiff" "$TEXT_EN"
afconvert "$OUTPUT_DIR/test_short.aiff" "$OUTPUT_DIR/test_short.m4a" -d aac -f m4af -s 3
rm "$OUTPUT_DIR/test_short.aiff"
echo "  -> test_short.m4a"

# 4. MP3 format (via afconvert or ffmpeg fallback)
echo "[4/6] Generating MP3..."
say -o "$OUTPUT_DIR/test_short_mp3.aiff" "$TEXT_EN"
if command -v ffmpeg &>/dev/null; then
    ffmpeg -y -i "$OUTPUT_DIR/test_short_mp3.aiff" "$OUTPUT_DIR/test_short.mp3" -loglevel error
else
    afconvert "$OUTPUT_DIR/test_short_mp3.aiff" "$OUTPUT_DIR/test_short.mp3" -d '.mp3' -f MPG3 -b 128000 2>/dev/null \
        || echo "  (MP3 conversion not available — install ffmpeg or skip)"
fi
rm -f "$OUTPUT_DIR/test_short_mp3.aiff"
echo "  -> test_short.mp3"

# 5. Longer audio (~30 seconds, multiple sentences for diarization testing)
LONG_TEXT="This is the first sentence of a longer recording. \
The speech to text system should be able to handle longer audio files. \
It should also show progress as it processes the audio. \
This recording contains multiple sentences to test segmentation. \
Finally, we want to make sure the entire transcription completes successfully."
echo "[5/6] Generating longer WAV (~30s)..."
say -r 140 -o "$OUTPUT_DIR/test_long.aiff" "$LONG_TEXT"
afconvert "$OUTPUT_DIR/test_long.aiff" "$OUTPUT_DIR/test_long.wav" -d LEI16 -f WAVE
rm "$OUTPUT_DIR/test_long.aiff"
echo "  -> test_long.wav"

# 6. FLAC format
echo "[6/6] Generating FLAC..."
say -o "$OUTPUT_DIR/test_short_flac.aiff" "$TEXT_EN"
if command -v ffmpeg &>/dev/null; then
    ffmpeg -y -i "$OUTPUT_DIR/test_short_flac.aiff" "$OUTPUT_DIR/test_short.flac" -loglevel error
else
    afconvert "$OUTPUT_DIR/test_short_flac.aiff" "$OUTPUT_DIR/test_short.flac" -d flac -f flac 2>/dev/null \
        || echo "  (FLAC conversion not available — install ffmpeg or skip)"
fi
rm -f "$OUTPUT_DIR/test_short_flac.aiff"
echo "  -> test_short.flac"

echo ""
echo "=== Done! Generated files: ==="
ls -lh "$OUTPUT_DIR"/test_*
echo ""
echo "Test plan:"
echo "  1. Drag test_short.m4a into the drop zone    → verify m4a drag works"
echo "  2. Import test_short_en.wav via button        → verify quick transcription"
echo "  3. Import test_long.wav                       → verify progress bar advances"
echo "  4. Click Cancel during test_long.wav          → verify cancel works"
echo "  5. Click a recent transcription               → verify result displays"
echo "  6. Import test_short.mp3                      → verify mp3 format"
echo "  7. Import test_short.flac                     → verify flac format"
