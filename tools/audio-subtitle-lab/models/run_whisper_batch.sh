#!/usr/bin/env bash
set -euo pipefail

# === run_whisper_batch.sh ===
# Batch-transcribe all audio chunks in segments/audio_parts/
# using faster-whisper and output SRTs to segments/srt_whisper/.
#
# Usage:
#   ./models/run_whisper_batch.sh
#
# Requirements:
#   - ffmpeg
#   - faster-whisper installed in an active conda environment
#   - models/asr_to_srt.py available
#
# Example:
#   conda activate whisper-mac
#   ./models/run_whisper_batch.sh

# Get project root relative to this script
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

AUDIO_DIR="${ROOT}/segments/audio_parts"
OUT_DIR="${ROOT}/segments/srt_whisper"
SCRIPT="${ROOT}/models/asr_to_srt.py"

# Check dependencies
if ! command -v python >/dev/null 2>&1; then
  echo "❌ Python not found. Activate your conda environment first:"
  echo "   conda activate whisper-mac"
  exit 1
fi

if [[ ! -f "$SCRIPT" ]]; then
  echo "❌ asr_to_srt.py not found at $SCRIPT"
  exit 1
fi

if [[ ! -d "$AUDIO_DIR" ]]; then
  echo "❌ Audio directory not found: $AUDIO_DIR"
  exit 1
fi

mkdir -p "$OUT_DIR"

echo "==> Transcribing audio chunks with faster-whisper..."
echo "    Input directory:  $AUDIO_DIR"
echo "    Output directory: $OUT_DIR"
echo

# Loop through each MP3 in audio_parts
shopt -s nullglob
for a in "$AUDIO_DIR"/audio_part_*.mp3; do
  base="$(basename "$a" .mp3)"
  out="${OUT_DIR}/${base}_rel_whisper.srt"

  echo "🎧 Processing: $base"
  python "$SCRIPT" "$a" \
    -o "$out" \
    --model large-v3 \
    --device metal \
    --vad
  echo "✅ Saved: $out"
  echo
done
shopt -u nullglob

echo "✅ All segments processed successfully!"
