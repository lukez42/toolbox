#!/usr/bin/env bash
set -euo pipefail

# === split_audio_srt.sh ===
# Split audio.MP3 and audio.srt into 20-minute aligned chunks.
# Output:
#   segments/audio_parts/audio_part_XXX.mp3
#   segments/srt_parts/audio_part_XXX_rel.srt
#   segments/srt_abs/audio_part_XXX_abs.srt
#
# Requires: ffmpeg, python3

INPUT_MP3="audio.MP3"
INPUT_SRT="audio.srt"
SEGMENT_SEC="${SEGMENT_SEC:-1200}"   # default 20 minutes per chunk

# Output dirs (concise, new naming)
AUDIO_DIR="segments/audio_parts"
SRT_REL_DIR="segments/srt_parts"
SRT_ABS_DIR="segments/srt_abs"

mkdir -p "$AUDIO_DIR" "$SRT_REL_DIR" "$SRT_ABS_DIR"

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "❌ ffmpeg not found. Install via:  brew install ffmpeg"
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "❌ python3 not found. Install via:  brew install python"
  exit 1
fi

if [[ ! -f "$INPUT_MP3" ]]; then
  echo "❌ $INPUT_MP3 not found in $(pwd)"
  exit 1
fi

if [[ ! -f "$INPUT_SRT" ]]; then
  echo "❌ $INPUT_SRT not found in $(pwd)"
  exit 1
fi

echo "==> Splitting audio into ~${SEGMENT_SEC}s chunks..."
ffmpeg -hide_banner -loglevel error -i "$INPUT_MP3" \
  -f segment -segment_time "$SEGMENT_SEC" -c copy -map 0 -reset_timestamps 1 \
  "${AUDIO_DIR}/audio_part_%03d.mp3"

echo "==> Splitting SRT to match (REL and ABS per part)..."
python3 <<'EOF'
import re, math
from pathlib import Path

INPUT_SRT = Path("audio.srt")
SRT_REL_DIR = Path("segments/srt_parts")
SRT_ABS_DIR = Path("segments/srt_abs")
SEG = int(Path(".").joinpath().anchor or 0)  # dummy init to satisfy linters
SEG = 1200  # keep in sync with shell default or SEGMENT_SEC env (shell runs ffmpeg)

# If you export SEGMENT_SEC env from shell, we can read it via a small shim:
import os
try:
    SEG = int(os.environ.get("SEGMENT_SEC", "1200"))
except:
    SEG = 1200

TIME_RE = re.compile(r"(\d{2}):(\d{2}):(\d{2}),(\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2}),(\d{3})")

def t2ms(h,m,s,ms): return ((int(h)*3600+int(m)*60+int(s))*1000+int(ms))
def ms2t(ms):
    if ms < 0: ms = 0
    h=ms//3600000; ms%=3600000
    m=ms//60000; ms%=60000
    s=ms//1000; ms%=1000
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"

raw = INPUT_SRT.read_text(encoding="utf-8", errors="ignore").strip()
blocks = re.split(r"\r?\n\r?\n+", raw)
cues=[]
for b in blocks:
    lines=b.splitlines()
    if not lines: continue
    time_ix = None
    for i, line in enumerate(lines):
        if TIME_RE.search(line):
            time_ix = i
            break
    if time_ix is None: 
        continue
    m = TIME_RE.search(lines[time_ix])
    if not m: 
        continue
    sh,sm,ss,sms,eh,em,es,ems = m.groups()
    start=t2ms(sh,sm,ss,sms)
    end=t2ms(eh,em,es,ems)
    text="\n".join(lines[time_ix+1:]).strip()
    if text:
        cues.append((start,end,text))

if not cues:
    print("❌ No cues parsed; check SRT file.")
    raise SystemExit(1)

last_end = max(e for _,e,_ in cues)
num_parts = math.ceil(last_end/(SEG*1000)) or 1

def split_cue(start,end,text,seg_start,seg_end):
    s=max(start,seg_start)
    e=min(end,seg_end)
    if e<=s: return []
    return [(s,e,text)]

SRT_REL_DIR.mkdir(parents=True, exist_ok=True)
SRT_ABS_DIR.mkdir(parents=True, exist_ok=True)

for part in range(num_parts):
    seg_start = part*SEG*1000
    seg_end   = seg_start + SEG*1000
    part_cues=[]
    for s,e,t in cues:
        part_cues.extend(split_cue(s,e,t,seg_start,seg_end))
    if not part_cues:
        continue
    part_cues.sort(key=lambda x:(x[0],x[1]))

    abs_path = SRT_ABS_DIR / f"audio_part_{part:03d}_abs.srt"
    rel_path = SRT_REL_DIR / f"audio_part_{part:03d}_rel.srt"

    with abs_path.open("w",encoding="utf-8") as f:
        for i,(s,e,t) in enumerate(part_cues,1):
            f.write(f"{i}\n{ms2t(s)} --> {ms2t(e)}\n{t}\n\n")

    with rel_path.open("w",encoding="utf-8") as f:
        for i,(s,e,t) in enumerate(part_cues,1):
            f.write(f"{i}\n{ms2t(s-seg_start)} --> {ms2t(e-seg_start)}\n{t}\n\n")

print("✅ SRT split complete.")
EOF

echo
echo "==> Done."
echo "Upload pairs like:"
echo "  segments/audio_parts/audio_part_000.mp3  +  segments/srt_parts/audio_part_000_rel.srt"
