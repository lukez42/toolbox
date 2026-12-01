#!/usr/bin/env python3
"""
Headless CLI Chinese video/audio transcriber powered by mlx-qwen3-asr (Apple Silicon MLX).

Modes:
  1. Single/multi file:  ~/Siphon/.venv/bin/python watch_transcribe.py path/to/video.mp4
  2. Watch inbox folder: ~/Siphon/.venv/bin/python watch_transcribe.py --watch --srt --model 1.7b
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path

SIPHON_HOME = Path(os.environ.get("SIPHON_HOME", Path.home() / "Siphon")).expanduser()
OUTPUT_DIR = Path(os.environ.get("SIPHON_OUTPUT_DIR", Path.home() / "Downloads" / "Siphon")).expanduser()
INBOX_DIR = OUTPUT_DIR / "Videos"
OUT_DIR = OUTPUT_DIR / "Transcripts"
ASR_BIN = SIPHON_HOME / ".venv" / "bin" / "mlx-qwen3-asr"
MEDIA_EXTS = {".mp4", ".m4a", ".mov", ".mkv", ".webm", ".mp3", ".wav", ".aac", ".flv"}

MODEL_MAP = {
    "0.6b": "Qwen/Qwen3-ASR-0.6B",
    "1.7b": "Qwen/Qwen3-ASR-1.7B",
}


def wait_until_stable(path: Path, checks: int = 3, interval: float = 1.0) -> bool:
    prev_size = -1
    stable_count = 0
    while stable_count < checks:
        if not path.exists():
            return False
        size = path.stat().st_size
        if size > 0 and size == prev_size:
            stable_count += 1
        else:
            stable_count = 0
            prev_size = size
        time.sleep(interval)
    return True


def probe_duration(path: Path) -> float | None:
    try:
        out = subprocess.check_output(
            [
                "ffprobe",
                "-v",
                "error",
                "-show_entries",
                "format=duration",
                "-of",
                "default=noprint_wrappers=1:nokey=1",
                str(path),
            ],
            text=True,
        ).strip()
        return float(out)
    except Exception:
        return None


def transcribe_file(
    media_path: Path,
    model_id: str,
    context: str | None = None,
    with_srt: bool = False,
    out_dir: Path = OUT_DIR,
) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    dur = probe_duration(media_path)
    dur_str = f"{dur:.1f}s" if dur else "unknown duration"
    print(f"\n[ASR] Transcribing: {media_path.name} ({dur_str}) using {model_id}...")

    auto_ctx = context or media_path.stem.replace("_", " ").replace("-", " ")

    cmd = [
        str(ASR_BIN),
        str(media_path),
        "--model",
        model_id,
        "--language",
        "Chinese",
        "--context",
        auto_ctx,
        "-o",
        str(out_dir),
        "-f",
        "all" if with_srt else "txt",
        "--no-progress",
    ]
    if with_srt:
        cmd.append("--timestamps")

    t0 = time.perf_counter()
    res = subprocess.run(cmd, text=True)
    elapsed = time.perf_counter() - t0
    if res.returncode != 0:
        raise RuntimeError(f"mlx-qwen3-asr exited with code {res.returncode}")

    txt_path = out_dir / f"{media_path.stem}.txt"
    rtf = f" ({dur / elapsed:.1f}x real-time)" if dur and elapsed > 0 else ""
    chars = len(txt_path.read_text(encoding="utf-8")) if txt_path.exists() else 0
    print(f"[DONE] {txt_path} | {chars} chars | {elapsed:.2f}s{rtf}")
    return txt_path


def watch_loop(inbox: Path, model_id: str, context: str | None, with_srt: bool, out_dir: Path) -> None:
    inbox.mkdir(parents=True, exist_ok=True)
    out_dir.mkdir(parents=True, exist_ok=True)
    seen: set[Path] = set()

    for f in inbox.iterdir():
        if f.is_file() and f.suffix.lower() in MEDIA_EXTS:
            if (out_dir / f"{f.stem}.txt").exists():
                seen.add(f.resolve())

    print(f"[WATCH] Monitoring: {inbox}")
    print(f"[WATCH] Transcripts -> {out_dir}")
    print(f"[WATCH] Model: {model_id} | SRT timestamps: {with_srt}")
    print("[WATCH] Drop or save any Chinese video/audio here. Press Ctrl+C to stop.")

    try:
        while True:
            for f in sorted(inbox.iterdir()):
                if not f.is_file() or f.name.startswith("."):
                    continue
                if f.suffix.lower() not in MEDIA_EXTS:
                    continue
                resolved = f.resolve()
                if resolved in seen:
                    continue
                print(f"\n[NEW] Detected {f.name} — waiting for download to finish...")
                if wait_until_stable(f):
                    try:
                        transcribe_file(f, model_id=model_id, context=context, with_srt=with_srt, out_dir=out_dir)
                        seen.add(resolved)
                    except Exception as exc:
                        print(f"[ERROR] Failed on {f.name}: {exc}", file=sys.stderr)
            time.sleep(1.0)
    except KeyboardInterrupt:
        print("\n[WATCH] Stopped.")


def main() -> None:
    parser = argparse.ArgumentParser(description="Local Chinese video/audio transcriber (mlx-qwen3-asr)")
    parser.add_argument("files", nargs="*", help="Media file(s) to transcribe immediately")
    parser.add_argument("--watch", action="store_true", help=f"Watch {INBOX_DIR} for new videos")
    parser.add_argument("--inbox", type=Path, default=INBOX_DIR, help="Folder to watch when using --watch")
    parser.add_argument("--out", type=Path, default=OUT_DIR, help="Output folder for transcripts")
    parser.add_argument("--model", default="1.7b", help="Model shortcut ('0.6b' or '1.7b') or HuggingFace repo ID")
    parser.add_argument("--context", default=None, help="Domain keywords to bias Chinese recognition")
    parser.add_argument("--srt", action="store_true", help="Also generate timestamped .srt/.vtt/.json subtitles")
    args = parser.parse_args()

    if not ASR_BIN.exists():
        sys.exit(f"Missing {ASR_BIN}. Run ./setup.sh inside tools/siphon/ first.")

    model_id = MODEL_MAP.get(args.model.lower(), args.model)

    if args.files:
        for raw in args.files:
            p = Path(raw).expanduser().resolve()
            if not p.exists():
                print(f"[SKIP] Not found: {p}", file=sys.stderr)
                continue
            transcribe_file(p, model_id=model_id, context=args.context, with_srt=args.srt, out_dir=args.out)

    if args.watch or not args.files:
        watch_loop(args.inbox, model_id=model_id, context=args.context, with_srt=args.srt, out_dir=args.out)


if __name__ == "__main__":
    main()
