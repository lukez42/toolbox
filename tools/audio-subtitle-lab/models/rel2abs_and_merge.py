#!/usr/bin/env python3
import re, sys, glob
from pathlib import Path

# Usage:
#   python3 models/rel2abs_and_merge.py <segments_dir> <segment_seconds> <output_srt>
# Example:
#   python3 models/rel2abs_and_merge.py segments/corrected 1200 chatgpt_merged_abs.srt
#
# Expects (preferably) files like:
#   audio_part_000_rel_corrected.srt
#   audio_part_001_rel_corrected.srt
# Fallback:
#   audio_part_000_rel.srt
#   audio_part_001_rel.srt
# Legacy supported:
#   mp3_srt_part_000_rel_corrected.srt / mp3_srt_part_000_rel.srt

TIME_RE = re.compile(
    r"(\d{2}):(\d{2}):(\d{2}),(\d{3})\s*-->\s*" r"(\d{2}):(\d{2}):(\d{2}),(\d{3})"
)


def t2ms(h, m, s, ms):
    return (int(h) * 3600 + int(m) * 60 + int(s)) * 1000 + int(ms)


def ms2t(ms):
    if ms < 0:
        ms = 0
    h = ms // 3_600_000
    ms %= 3_600_000
    m = ms // 60_000
    ms %= 60_000
    s = ms // 1_000
    ms %= 1_000
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def parse_srt(path: Path):
    raw = path.read_text(encoding="utf-8", errors="ignore").strip()
    blocks = re.split(r"\r?\n\r?\n+", raw)
    cues = []
    for b in blocks:
        lines = b.splitlines()
        if not lines:
            continue
        # find timing line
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
        sh, sm, ss, sms, eh, em, es, ems = m.groups()
        start = t2ms(sh, sm, ss, sms)
        end = t2ms(eh, em, es, ems)
        text = "\n".join(lines[time_ix + 1 :]).strip()
        if text:
            cues.append((start, end, text))
    return cues


def write_srt(cues, out_path: Path):
    with out_path.open("w", encoding="utf-8") as f:
        for i, (s, e, t) in enumerate(cues, 1):
            f.write(f"{i}\n{ms2t(s)} --> {ms2t(e)}\n{t}\n\n")


def main():
    if len(sys.argv) < 4:
        print(
            "Usage: python3 rel2abs_and_merge.py <segments_dir> <segment_seconds> <output_srt>"
        )
        sys.exit(1)

    segments_dir = Path(sys.argv[1])
    seg_sec = int(sys.argv[2])
    out_srt = Path(sys.argv[3])

    # Preferred (new) patterns first
    patterns = [
        str(segments_dir / "audio_part_*_rel_corrected.srt"),
        str(segments_dir / "audio_part_*_rel.srt"),
        # Legacy fallback:
        str(segments_dir / "mp3_srt_part_*_rel_corrected.srt"),
        str(segments_dir / "mp3_srt_part_*_rel.srt"),
    ]

    files = []
    for p in patterns:
        found = sorted(glob.glob(p))
        if found:
            files = found
            break

    if not files:
        print(f"No segment SRT files found in {segments_dir}.")
        sys.exit(1)

    # Extract part index from either naming scheme
    part_re_new = re.compile(r"(?:^|/)audio_part_(\d{3})_rel")
    part_re_old = re.compile(r"(?:^|/)mp3_srt_part_(\d{3})_rel")

    seg_ms = seg_sec * 1000
    merged = []

    for path_str in files:
        path = Path(path_str)
        m = part_re_new.search(path_str) or part_re_old.search(path_str)
        if not m:
            print(f"Skipping (cannot determine part index): {path}")
            continue

        part_idx = int(m.group(1))
        offset = part_idx * seg_ms  # segment start in absolute ms

        cues = parse_srt(path)
        for s, e, t in cues:
            merged.append((s + offset, e + offset, t))

    # Sort by absolute start, then end
    merged.sort(key=lambda x: (x[0], x[1]))
    write_srt(merged, out_srt)
    print(f"✅ Merged {len(files)} segment files into: {out_srt}")


if __name__ == "__main__":
    main()
