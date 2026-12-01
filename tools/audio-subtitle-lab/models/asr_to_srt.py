#!/usr/bin/env python3
# asr_to_srt.py
# Transcribe audio to SRT using faster-whisper on Apple Silicon (M1/M2/M3).
# Designed for use inside audio-subtitle-lab with segments/audio_parts/ and segments/srt_whisper/.

import argparse
import os
import sys
from pathlib import Path
from typing import List

try:
    from faster_whisper import WhisperModel
except ImportError:
    print(
        "❌ Missing dependency: faster-whisper. Install with:\n  pip install faster-whisper"
    )
    sys.exit(1)


def srt_timestamp(seconds: float) -> str:
    """Convert seconds → SRT time format HH:MM:SS,mmm."""
    if seconds < 0:
        seconds = 0.0
    ms = int(round(seconds * 1000.0))
    h = ms // 3_600_000
    ms %= 3_600_000
    m = ms // 60_000
    ms %= 60_000
    s = ms // 1000
    ms %= 1000
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def wrap_lines(text: str, width: int = 42, max_lines: int = 2) -> List[str]:
    """Greedy word wrap for subtitle readability."""
    words = text.strip().split()
    if not words:
        return [""]
    lines, line = [], words[0]
    for w in words[1:]:
        if len(line) + 1 + len(w) <= width:
            line += " " + w
        else:
            lines.append(line)
            line = w
    lines.append(line)
    if len(lines) > max_lines:
        head = lines[: max_lines - 1]
        tail = " ".join(lines[max_lines - 1 :])
        lines = head + [tail]
    return lines


def transcribe_audio(audio_path: Path, out_path: Path, args):
    print(f"🎧 Transcribing {audio_path.name} → {out_path.name}")
    model = WhisperModel(
        args.model,
        device=args.device,
        compute_type=args.compute_type,
    )

    segments, info = model.transcribe(
        str(audio_path),
        language=args.language,
        beam_size=args.beam_size,
        best_of=args.best_of,
        vad_filter=args.vad,
        vad_parameters=dict(min_silence_duration_ms=args.min_silence_ms),
        condition_on_previous_text=args.condition_on_previous_text,
        temperature=0.0,
        initial_prompt=None,
    )

    if info.language:
        print(
            f"   Detected language: {info.language} (p≈{getattr(info, 'language_probability', 1.0):.2f})"
        )

    idx = 1
    with open(out_path, "w", encoding="utf-8") as srt:
        for seg in segments:
            start = seg.start if seg.start is not None else 0.0
            end = seg.end if seg.end is not None else (start + 0.001)
            text = (seg.text or "").strip()
            lines = wrap_lines(
                text, width=args.max_line_width, max_lines=args.max_lines
            )
            srt.write(f"{idx}\n{srt_timestamp(start)} --> {srt_timestamp(end)}\n")
            srt.write("\n".join(lines) + "\n\n")
            idx += 1

    print(f"✅ Saved: {out_path}\n")


def main():
    parser = argparse.ArgumentParser(
        description="Transcribe audio to SRT using faster-whisper on Apple Silicon."
    )
    parser.add_argument(
        "audio_path",
        help="Path to input audio file (e.g. segments/audio_parts/audio_part_000.mp3)",
    )
    parser.add_argument(
        "-o",
        "--output",
        help="Output SRT file path (default: same stem + _rel_whisper.srt)",
    )
    parser.add_argument(
        "--model",
        default="large-v3",
        help="Whisper model size (tiny, base, small, medium, large-v3)",
    )
    parser.add_argument(
        "--device", default="metal", help="Device: metal (M-series), cpu, or cuda"
    )
    parser.add_argument(
        "--compute-type",
        default="int8_float16",
        help="CTranslate2 compute type (int8_float16 is ideal)",
    )
    parser.add_argument(
        "--beam-size",
        type=int,
        default=5,
        help="Beam search size (higher = slower but more accurate)",
    )
    parser.add_argument(
        "--best-of", type=int, default=1, help="Best-of candidates (non-beam search)"
    )
    parser.add_argument(
        "--language",
        default=None,
        help='Force language code (e.g. "en"). Default: auto-detect',
    )
    parser.add_argument(
        "--vad", action="store_true", help="Enable VAD-based silence segmentation"
    )
    parser.add_argument(
        "--min-silence-ms", type=int, default=500, help="VAD: minimum silence (ms)"
    )
    parser.add_argument(
        "--condition-on-previous-text",
        action="store_true",
        help="Use context for better coherence",
    )
    parser.add_argument(
        "--max-line-width", type=int, default=42, help="Max characters per line"
    )
    parser.add_argument(
        "--max-lines", type=int, default=2, help="Max lines per subtitle block"
    )
    args = parser.parse_args()

    audio_path = Path(args.audio_path)
    if not audio_path.exists():
        print(f"❌ Input not found: {audio_path}", file=sys.stderr)
        sys.exit(1)

    if args.output:
        out_path = Path(args.output)
    else:
        out_dir = Path("segments/srt_whisper")
        out_dir.mkdir(parents=True, exist_ok=True)
        out_path = out_dir / f"{audio_path.stem}_rel_whisper.srt"

    transcribe_audio(audio_path, out_path, args)


if __name__ == "__main__":
    main()
