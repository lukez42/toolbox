#!/usr/bin/env bash
set -euo pipefail

# === merge_srt.sh ===
# Merge ChatGPT-corrected segment SRTs into a single absolute-timed SRT.
#
# Usage:
#   ./scripts/merge_srt.sh [segments_dir] [segment_seconds] [output_name]
#
# Defaults:
#   segments_dir     = segments/corrected
#   segment_seconds  = 1200   (20 minutes)
#   output_name      = chatgpt_merged_abs.srt
#
# Notes:
# - Looks for files like: audio_part_XXX_rel_corrected.srt
#   Falls back to:        audio_part_XXX_rel.srt
# - Requires: python3 and models/rel2abs_and_merge.py

SEG_DIR="${1:-segments/corrected}"
SEGMENT_SEC="${2:-1200}"
OUT_NAME="${3:-chatgpt_merged_abs.srt}"

# Where the merger script lives
MERGER="models/rel2abs_and_merge.py"

if ! command -v python3 >/dev/null 2>&1; then
  echo "❌ python3 not found."
  exit 1
fi

if [[ ! -f "$MERGER" ]]; then
  echo "❌ Cannot find $MERGER"
  exit 1
fi

echo "==> Merging SRTs from: $SEG_DIR"
echo "==> Segment length:    ${SEGMENT_SEC}s"
echo "==> Output:            $OUT_NAME"
python3 "$MERGER" "$SEG_DIR" "$SEGMENT_SEC" "$OUT_NAME"
echo "✅ Done. Output: $OUT_NAME"
