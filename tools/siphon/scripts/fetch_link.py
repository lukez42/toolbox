#!/usr/bin/env python3
"""
Universal multi-platform media, caption, hashtag & official-subtitle bundler for Siphon.
Every post or video link is saved into its own clean bundle folder:
  <out_root>/<Title>/
    ├── <Title>.mp4  (or 01.jpg, 02.jpg, ... for photo carousels)
    ├── post.md      (Title, Author, Platform, URL, Date, Stats, Full Caption, #Hashtags)
    ├── metadata.json (Structured metadata for downstream AI workflows)
    └── transcript.txt / .srt / .vtt (when official captions or ASR transcription runs)

Supports raw share text or URLs from:
  - Douyin (v.douyin.com / douyin.com) — watermark-free MP4 & photo carousels
  - RedNote / Xiaohongshu (rednote.com / xiaohongshu.com / xhslink.com) — MP4 & photo carousels
  - Bilibili (b23.tv / bilibili.com, including /en/video/) — chunked 1080p H.264+AAC MP4 or audio
  - YouTube & 1000+ other sites — official manual captions fast-path, localized title & audio/MP4
  - Direct image URLs (.jpg/.png/.webp/.gif)

Streams status lines to stdout for live GUI progress:
  STATUS:<message>
  PROGRESS:<0-100>
  RESULT:<json>
"""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime
import glob
import html as html_lib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any


URL_RE = re.compile(r"(?:https?://|www\.)[^\s<>\"'\]）】》]+")
YOUTUBE_ID_RE = re.compile(r"(?:youtu\.be/|youtube\.com/(?:watch\?.*?v=|shorts/|embed/|live/))([A-Za-z0-9_-]{11})")
BILI_LANG_RE = re.compile(r"(https?://(?:www\.|m\.)?bilibili\.com)/[a-z]{2}(?:-[A-Za-z]+)?(/video/)")
DIRECT_IMAGE_EXT_RE = re.compile(r"\.(jpe?g|png|webp|gif|heic|bmp)(?:[?#].*)?$", re.I)
HASHTAG_RE = re.compile(r"#([^#@\s\[\]【】()（）,，。!！?？;；:：/\\|]+)")
XHS_TOPIC_RE = re.compile(r"#([^#\[]+?)\[话题\]#")
VTT_TS_RE = re.compile(
    r"^(?:(\d{1,2}):)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(?:(\d{1,2}):)?(\d{2}):(\d{2})[.,](\d{3})"
)
CHROME_CANDIDATES = [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
]
DEFAULT_UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)


def emit(tag: str, payload: Any) -> None:
    if isinstance(payload, (dict, list)):
        print(f"{tag}:{json.dumps(payload, ensure_ascii=False)}", flush=True)
    else:
        print(f"{tag}:{payload}", flush=True)


def extract_url(raw_text: str) -> str | None:
    m = URL_RE.search(raw_text.strip())
    if not m:
        return None
    url = m.group(0).rstrip(".,;:!?，。；：！？")
    if url.startswith("www."):
        url = "https://" + url
    url = BILI_LANG_RE.sub(r"\1\2", url)
    return url


def detect_platform(url: str) -> str:
    low = url.lower()
    if "douyin.com" in low or "iesdouyin.com" in low:
        return "douyin"
    if "xiaohongshu.com" in low or "xhslink.com" in low or "rednote.com" in low:
        return "xiaohongshu"
    if "bilibili.com" in low or "b23.tv" in low:
        return "bilibili"
    if "youtube.com" in low or "youtu.be" in low:
        return "youtube"
    if "instagram.com" in low or "instagr.am" in low:
        return "instagram"
    if DIRECT_IMAGE_EXT_RE.search(low):
        return "image"
    return "web"


def http_get_bytes(url: str, headers: dict[str, str] | None = None, timeout: int = 30) -> tuple[bytes, str]:
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    hdrs = {"User-Agent": DEFAULT_UA}
    if headers:
        hdrs.update(headers)
    req = urllib.request.Request(url, headers=hdrs)
    with opener.open(req, timeout=timeout) as resp:
        ctype = (resp.headers.get("Content-Type") or "").lower()
        return resp.read(), ctype


def fetch_youtube_localized_title(url: str, lang_code: str) -> str | None:
    """Fetches YouTube's auto-translated/localized title (e.g. English) from videoPrimaryInfoRenderer."""
    m = YOUTUBE_ID_RE.search(url)
    if not m or lang_code not in ("en", "zh"):
        return None
    vid = m.group(1)
    hl = "en" if lang_code == "en" else "zh-CN"
    accept_lang = "en-US,en;q=0.9" if lang_code == "en" else "zh-CN,zh;q=0.9"
    try:
        raw, _ = http_get_bytes(
            f"https://www.youtube.com/watch?v={vid}&hl={hl}",
            headers={"Accept-Language": accept_lang},
            timeout=10,
        )
        html = raw.decode("utf-8", errors="replace")
        tm = re.search(r'"videoPrimaryInfoRenderer":\{"title":\{"runs":\[\{"text":"((?:\\.|[^"\\])+)"', html)
        if tm:
            decoded = json.loads(f'"{tm.group(1)}"')
            if decoded and decoded.strip():
                return decoded.strip()
    except Exception:
        pass
    return None


def sanitize_filename(name: str, fallback: str = "media") -> str:
    cleaned = re.sub(r'[\\/:*?"<>|\r\n\t]+', " ", name or "").strip()
    cleaned = re.sub(r"\s+", " ", cleaned)
    cleaned = cleaned[:80].strip(" .")
    return cleaned or fallback


def find_bin(name: str) -> str:
    venv_bin = os.path.join(os.path.dirname(sys.executable), name)
    if os.path.isfile(venv_bin) and os.access(venv_bin, os.X_OK):
        return venv_bin
    for d in ("/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return shutil.which(name) or name


def find_chromium_executable() -> str | None:
    cache_root = Path.home() / "Library" / "Caches" / "ms-playwright"
    patterns = [
        str(cache_root / "chromium-*" / "chrome-mac*" / "Google Chrome for Testing.app" / "Contents" / "MacOS" / "Google Chrome for Testing"),
        str(cache_root / "chromium-*" / "chrome-mac*" / "Chromium.app" / "Contents" / "MacOS" / "Chromium"),
        str(cache_root / "chromium_headless_shell-*" / "chrome-headless-shell-mac*" / "chrome-headless-shell"),
    ]
    for pat in patterns:
        hits = sorted(glob.glob(pat), reverse=True)
        for h in hits:
            if os.access(h, os.X_OK):
                return h
    for c in CHROME_CANDIDATES:
        if os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


def bundle_dir_for(out_root: Path, title: str, fallback: str = "post") -> Path:
    """Returns a deterministic per-post bundle folder <out_root>/<Sanitized Title>/ so
    Save Media + Transcribe on the same post bundle all assets cleanly in one folder."""
    stem = sanitize_filename(title, fallback=fallback)
    folder = out_root / stem
    folder.mkdir(parents=True, exist_ok=True)
    return folder


def clean_caption_and_hashtags(raw_desc: str, extra_tags: list[str] | None = None) -> tuple[str, list[str]]:
    """Normalizes platform topic syntax (e.g. RedNote '#tag[话题]#') and extracts deduplicated #hashtags."""
    text = (raw_desc or "").replace("\r\n", "\n").replace("\r", "\n")
    found: list[str] = []
    seen_low: set[str] = set()

    def add_tag(raw_tag: str) -> None:
        t = raw_tag.strip().lstrip("#").strip()
        if not t or len(t) > 60:
            return
        key = t.lower()
        if key not in seen_low:
            seen_low.add(key)
            found.append(f"#{t}")

    # Replace RedNote #topic[话题]# with clean #topic
    def _xhs_repl(m: re.Match[str]) -> str:
        tag = m.group(1).strip()
        add_tag(tag)
        return f"#{tag}"

    text = XHS_TOPIC_RE.sub(_xhs_repl, text)
    for m in HASHTAG_RE.finditer(text):
        add_tag(m.group(1))
    for t in (extra_tags or []):
        if isinstance(t, str):
            add_tag(t)

    return text.strip(), found


def format_timestamp(ts: Any) -> str:
    if not ts:
        return ""
    if isinstance(ts, str):
        s = ts.strip()
        if re.fullmatch(r"\d{8}", s):
            return f"{s[:4]}-{s[4:6]}-{s[6:8]}"
        return s
    try:
        v = float(ts)
        if v > 1e12:
            v = v / 1000.0
        if v > 1e8:
            return datetime.datetime.fromtimestamp(v).strftime("%Y-%m-%d %H:%M")
    except Exception:
        pass
    return ""


def format_size_short(num_bytes: int | float | None) -> str:
    if not num_bytes or num_bytes <= 0:
        return ""
    mb = float(num_bytes) / (1024.0 * 1024.0)
    if mb >= 1024.0:
        return f"{mb / 1024.0:.1f} GB"
    if mb >= 10.0:
        return f"{int(round(mb))} MB"
    return f"{mb:.1f} MB"


def estimate_format_bytes(fmt: dict[str, Any], duration_sec: float) -> int:
    sz = fmt.get("filesize") or fmt.get("filesize_approx")
    if sz and int(sz) > 0:
        return int(sz)
    tbr = fmt.get("tbr") or fmt.get("vbr") or fmt.get("abr")
    if tbr and duration_sec > 0:
        return int(float(tbr) * 1000.0 / 8.0 * float(duration_sec))
    return 0


def write_post_bundle_meta(
    bundle_dir: Path,
    *,
    platform: str,
    url: str,
    title: str,
    original_title: str = "",
    author: str = "",
    channel_url: str = "",
    caption: str = "",
    hashtags: list[str] | None = None,
    published_at: str = "",
    duration_sec: int = 0,
    stats: dict[str, Any] | None = None,
    media_type: str = "",
    media_files: list[str] | None = None,
    transcript_file: str = "",
    tech_meta: dict[str, Any] | None = None,
    chapters: list[dict[str, Any]] | None = None,
) -> tuple[Path, Path]:
    """Writes human-readable `post.md` and structured `metadata.json` into the post's bundle folder,
    merging cleanly with any existing `metadata.json` (e.g. when Transcribe runs after Save Media)."""
    bundle_dir.mkdir(parents=True, exist_ok=True)
    meta_path = bundle_dir / "metadata.json"
    existing: dict[str, Any] = {}
    if meta_path.exists():
        try:
            existing = json.loads(meta_path.read_text(encoding="utf-8"))
        except Exception:
            existing = {}

    merged_files: list[str] = list(existing.get("media_files") or [])
    for f in (media_files or []):
        if f and f not in merged_files:
            merged_files.append(f)

    clean_tags = hashtags if hashtags is not None else list(existing.get("hashtags") or [])
    clean_stats = {k: v for k, v in (stats or {}).items() if v not in (None, "", 0)}
    if not clean_stats and isinstance(existing.get("stats"), dict):
        clean_stats = existing["stats"]

    clean_tech = {k: v for k, v in (tech_meta or {}).items() if v not in (None, "", 0)}
    if isinstance(existing.get("tech"), dict):
        merged_tech = dict(existing["tech"])
        merged_tech.update(clean_tech)
        clean_tech = merged_tech

    clean_chapters = chapters if chapters else list(existing.get("chapters") or [])

    final_caption = caption.strip() if caption.strip() else (existing.get("caption") or "")
    final_transcript = transcript_file or (existing.get("transcript_file") or "")
    final_published = published_at or (existing.get("published_at") or "")
    final_channel_url = channel_url or (existing.get("channel_url") or "")
    final_orig_title = original_title or (existing.get("original_title") or "")
    if final_orig_title == title:
        final_orig_title = ""

    meta: dict[str, Any] = {
        "platform": platform,
        "url": url or existing.get("url") or "",
        "title": title or existing.get("title") or bundle_dir.name,
        "original_title": final_orig_title,
        "author": author or existing.get("author") or "",
        "channel_url": final_channel_url,
        "published_at": final_published,
        "duration_sec": duration_sec or existing.get("duration_sec") or 0,
        "media_type": media_type or existing.get("media_type") or "",
        "caption": final_caption,
        "hashtags": clean_tags,
        "stats": clean_stats,
        "tech": clean_tech,
        "chapters": clean_chapters,
        "media_files": merged_files,
        "transcript_file": final_transcript,
        "saved_at": datetime.datetime.now().isoformat(timespec="seconds"),
    }
    meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    # Build clean human-readable post.md
    md_lines: list[str] = [f"# {meta['title']}", ""]
    if meta["original_title"]:
        md_lines.append(f"- **Original Title:** {meta['original_title']}")
    if meta["author"]:
        if final_channel_url:
            md_lines.append(f"- **Author:** [{meta['author']}]({final_channel_url})")
        else:
            md_lines.append(f"- **Author:** {meta['author']}")
    md_lines.append(f"- **Platform:** {platform.capitalize()}")
    if meta["url"]:
        md_lines.append(f"- **Source:** {meta['url']}")
    if meta["published_at"]:
        md_lines.append(f"- **Published:** {meta['published_at']}")
    if meta["duration_sec"]:
        m, s = divmod(int(meta["duration_sec"]), 60)
        h, m = divmod(m, 60)
        dur_str = f"{h}:{m:02d}:{s:02d}" if h else f"{m}:{s:02d}"
        md_lines.append(f"- **Duration:** {dur_str}")
    if clean_tech:
        tech_bits = []
        if clean_tech.get("resolution"):
            tech_bits.append(str(clean_tech["resolution"]))
        if clean_tech.get("fps"):
            tech_bits.append(f"{clean_tech['fps']}fps")
        if clean_tech.get("dynamic_range") and str(clean_tech["dynamic_range"]).upper() != "SDR":
            tech_bits.append(str(clean_tech["dynamic_range"]))
        if clean_tech.get("vcodec"):
            tech_bits.append(str(clean_tech["vcodec"]))
        if clean_tech.get("file_size"):
            tech_bits.append(str(clean_tech["file_size"]))
        if tech_bits:
            media_lbl = "Audio" if meta["media_type"] == "audio" else "Video"
            md_lines.append(f"- **{media_lbl}:** {' · '.join(tech_bits)}")
    if clean_stats:
        stat_bits = [f"{k.replace('_', ' ').title()}: {v}" for k, v in clean_stats.items()]
        md_lines.append(f"- **Stats:** {' · '.join(stat_bits)}")
    if clean_tags:
        md_lines.append(f"- **Hashtags:** {' '.join(clean_tags)}")
    if merged_files:
        md_lines.append(f"- **Files:** {', '.join(merged_files)}")

    if clean_chapters:
        md_lines.extend(["", "## Chapters", ""])
        for ch in clean_chapters[:40]:
            st = int(float(ch.get("start_time") or 0))
            m, s = divmod(st, 60)
            h, m = divmod(m, 60)
            ts = f"{h}:{m:02d}:{s:02d}" if h else f"{m:02d}:{s:02d}"
            md_lines.append(f"- `{ts}` {ch.get('title') or ''}")

    if final_caption:
        md_lines.extend(["", "## Caption / Description", "", final_caption])

    md_path = bundle_dir / "post.md"
    md_path.write_text("\n".join(md_lines).strip() + "\n", encoding="utf-8")
    return md_path, meta_path


def detect_image_ext(data: bytes, content_type: str = "", url: str = "") -> str:
    if data[:3] == b"\xff\xd8\xff":
        return "jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "gif"
    if "png" in content_type:
        return "png"
    if "webp" in content_type:
        return "webp"
    if "gif" in content_type:
        return "gif"
    if "jpeg" in content_type or "jpg" in content_type:
        return "jpg"
    m = DIRECT_IMAGE_EXT_RE.search(url)
    if m:
        ext = m.group(1).lower()
        return "jpg" if ext == "jpeg" else ext
    return "jpg"


def convert_webp_to_jpg_if_possible(webp_path: Path) -> Path:
    ffmpeg = find_bin("ffmpeg")
    if not os.path.isfile(ffmpeg):
        return webp_path
    jpg_path = webp_path.with_suffix(".jpg")
    try:
        r = subprocess.run(
            [ffmpeg, "-y", "-loglevel", "error", "-i", str(webp_path), "-q:v", "2", str(jpg_path)],
            capture_output=True,
            timeout=20,
        )
        if r.returncode == 0 and jpg_path.exists() and jpg_path.stat().st_size > 0:
            webp_path.unlink(missing_ok=True)
            return jpg_path
    except Exception:
        pass
    return webp_path


def download_images_into_bundle(
    image_urls: list[str],
    bundle_dir: Path,
    headers: dict[str, str],
) -> list[str]:
    """Downloads all images concurrently (up to 6 parallel connections) into <bundle_dir>/01.jpg, 02.jpg, ..."""
    clean_urls: list[str] = []
    seen: set[str] = set()
    for u in image_urls:
        if not u:
            continue
        u = "https://" + u[len("http://"):] if u.startswith("http://") else u
        if u not in seen:
            seen.add(u)
            clean_urls.append(u)
    if not clean_urls:
        raise RuntimeError("No downloadable images found.")

    total = len(clean_urls)
    emit("STATUS", f"Downloading {total} image{'s' if total > 1 else ''}…")
    bundle_dir.mkdir(parents=True, exist_ok=True)

    results: dict[int, str] = {}
    done_count = 0
    done_lock = threading.Lock()

    def _fetch_one(idx: int, img_url: str) -> None:
        nonlocal done_count
        try:
            data, ctype = http_get_bytes(img_url, headers=headers, timeout=30)
            if len(data) >= 256:
                ext = detect_image_ext(data, ctype, img_url)
                dest = bundle_dir / f"{idx:02d}.{ext}"
                dest.write_bytes(data)
                if ext == "webp":
                    dest = convert_webp_to_jpg_if_possible(dest)
                with done_lock:
                    results[idx] = dest.name
        except Exception:
            pass
        finally:
            with done_lock:
                done_count += 1
                pct = min(99, max(5, int(done_count * 100 / total)))
                emit("PROGRESS", pct)

    workers = min(6, total)
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
        futs = [ex.submit(_fetch_one, i, u) for i, u in enumerate(clean_urls, start=1)]
        concurrent.futures.wait(futs)

    saved_names = [results[i] for i in sorted(results.keys())]
    if not saved_names:
        raise RuntimeError("Failed to download images from post.")
    emit("PROGRESS", 100)
    return saved_names


def format_speed_short(bps: float) -> str:
    if bps <= 0:
        return ""
    mbps = bps / (1024.0 * 1024.0)
    if mbps >= 10.0:
        return f"{mbps:.0f} MB/s"
    if mbps >= 1.0:
        return f"{mbps:.1f} MB/s"
    kbps = bps / 1024.0
    if kbps >= 1.0:
        return f"{kbps:.0f} KB/s"
    return ""


def download_stream(url: str, dest: Path, headers: dict[str, str]) -> Path:
    """Blazing-fast multi-connection HTTP Range downloader (8 parallel connections for >=4 MB files)
    with automatic fallback to buffered single-stream download."""
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    tmp = dest.with_suffix(dest.suffix + ".part")

    # Quick Range probe to check total size & multi-connection support
    total = 0
    supports_range = False
    try:
        probe_headers = dict(headers)
        probe_headers["Range"] = "bytes=0-0"
        req = urllib.request.Request(url, headers=probe_headers)
        with opener.open(req, timeout=15) as resp:
            cr = resp.headers.get("Content-Range") or ""
            m = re.search(r"/(\d+)$", cr)
            if resp.status == 206 and m:
                total = int(m.group(1))
                supports_range = True
            else:
                total = int(resp.headers.get("Content-Length") or 0)
    except Exception:
        supports_range = False

    # Parallel 8-connection download when supported and >= 4 MB
    if supports_range and total >= 4 * 1024 * 1024:
        num_parts = 8
        part_size = (total + num_parts - 1) // num_parts
        ranges = [
            (i * part_size, min(total - 1, (i + 1) * part_size - 1))
            for i in range(num_parts)
            if i * part_size < total
        ]
        try:
            fd = os.open(str(tmp), os.O_CREAT | os.O_RDWR | os.O_TRUNC, 0o644)
            os.ftruncate(fd, total)
            done_bytes = 0
            last_pct = -1
            last_emit_ts = 0.0
            start_ts = time.monotonic()
            lock = threading.Lock()
            abort_ev = threading.Event()

            def _dl_range(start_b: int, end_b: int) -> None:
                nonlocal done_bytes, last_pct, last_emit_ts
                cur = start_b
                local_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
                for attempt in range(3):
                    if abort_ev.is_set() or cur > end_b:
                        return
                    try:
                        rh = dict(headers)
                        rh["Range"] = f"bytes={cur}-{end_b}"
                        req_r = urllib.request.Request(url, headers=rh)
                        with local_opener.open(req_r, timeout=45) as r:
                            if r.status != 206:
                                raise RuntimeError(f"Expected 206, got {r.status}")
                            while cur <= end_b and not abort_ev.is_set():
                                chunk = r.read(256 * 1024)
                                if not chunk:
                                    break
                                max_len = end_b - cur + 1
                                if len(chunk) > max_len:
                                    chunk = chunk[:max_len]
                                os.pwrite(fd, chunk, cur)
                                cur += len(chunk)
                                with lock:
                                    done_bytes += len(chunk)
                                    now = time.monotonic()
                                    pct = min(99, max(1, int(done_bytes * 100 / total)))
                                    if pct > last_pct or (now - last_emit_ts >= 0.65 and pct >= last_pct):
                                        spd = format_speed_short(done_bytes / max(0.2, now - start_ts))
                                        emit("PROGRESS", f"{pct}|{spd}" if spd else pct)
                                        last_pct = pct
                                        last_emit_ts = now
                        if cur > end_b:
                            return
                    except Exception:
                        if attempt == 2:
                            abort_ev.set()
                            raise
                        time.sleep(0.4 * (attempt + 1))

            try:
                with concurrent.futures.ThreadPoolExecutor(max_workers=len(ranges)) as ex:
                    futs = [ex.submit(_dl_range, s, e) for s, e in ranges]
                    for fut in concurrent.futures.as_completed(futs):
                        fut.result()
            finally:
                os.close(fd)

            if not abort_ev.is_set() and tmp.exists() and tmp.stat().st_size == total:
                tmp.rename(dest)
                emit("PROGRESS", 100)
                return dest
        except Exception:
            try:
                tmp.unlink(missing_ok=True)
            except Exception:
                pass

    # Fallback: single high-buffer HTTPS stream
    req = urllib.request.Request(url, headers=headers)
    start_ts = time.monotonic()
    last_emit_ts = 0.0
    with opener.open(req, timeout=60) as resp:
        total = int(resp.headers.get("Content-Length") or 0)
        done = 0
        last_pct = -1
        with open(tmp, "wb") as f:
            while True:
                chunk = resp.read(512 * 1024)
                if not chunk:
                    break
                f.write(chunk)
                done += len(chunk)
                if total > 0:
                    now = time.monotonic()
                    pct = min(99, max(1, int(done * 100 / total)))
                    if pct > last_pct or (now - last_emit_ts >= 0.65 and pct >= last_pct):
                        spd = format_speed_short(done / max(0.2, now - start_ts))
                        emit("PROGRESS", f"{pct}|{spd}" if spd else pct)
                        last_pct = pct
                        last_emit_ts = now
        tmp.rename(dest)
    emit("PROGRESS", 100)
    return dest


def launch_persistent_stealth_context(p):
    siphon_home = Path(os.environ.get("SIPHON_HOME", Path.home() / "Siphon")).expanduser()
    profile_dir = siphon_home / ".browser_profile"
    profile_dir.mkdir(parents=True, exist_ok=True)
    args = ["--disable-blink-features=AutomationControlled", "--no-proxy-server"]
    common_kwargs: dict[str, Any] = {
        "headless": True,
        "locale": "zh-CN",
        "viewport": {"width": 1280, "height": 800},
        "args": args,
    }
    if os.path.isfile("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"):
        try:
            ctx = p.chromium.launch_persistent_context(str(profile_dir), channel="chrome", **common_kwargs)
            ctx.add_init_script("Object.defineProperty(navigator, 'webdriver', {get: () => undefined});")
            return ctx
        except Exception:
            pass
    exe = find_chromium_executable()
    if exe:
        common_kwargs["executable_path"] = exe
    ctx = p.chromium.launch_persistent_context(str(profile_dir), **common_kwargs)
    ctx.add_init_script("Object.defineProperty(navigator, 'webdriver', {get: () => undefined});")
    return ctx


# MARK: - Official Subtitles Fast-Path (YouTube)

def match_official_sub_lang(subtitles: dict[str, Any], preferred_lang: str, video_lang: str = "") -> str | None:
    """Matches preferred language against OFFICIAL manual `subtitles` ONLY (never automatic_captions)."""
    if not isinstance(subtitles, dict) or not subtitles:
        return None
    keys = list(subtitles.keys())
    low_map = {k.lower(): k for k in keys}

    pref = preferred_lang.strip().lower()
    if pref == "en":
        for c in ("en", "en-us", "en-gb", "en-orig", "en-ca", "en-au"):
            if c in low_map:
                return low_map[c]
        for k in keys:
            if k.lower().startswith("en-") or k.lower().startswith("en_"):
                return k
        return None

    if pref == "zh":
        for c in ("zh-hans", "zh-cn", "zh", "zh-sg", "zh-hant", "zh-tw", "zh-hk"):
            if c in low_map:
                return low_map[c]
        for k in keys:
            if k.lower().startswith("zh"):
                return k
        return None

    if pref and pref != "original":
        if pref in low_map:
            return low_map[pref]
        base = pref.split("-")[0]
        if base in low_map:
            return low_map[base]
        for k in keys:
            if k.lower().startswith(base + "-") or k.lower().startswith(base + "_"):
                return k
        return None

    vlang = (video_lang or "").strip().lower()
    if vlang:
        if vlang in low_map:
            return low_map[vlang]
        base = vlang.split("-")[0]
        if base in low_map:
            return low_map[base]
        for k in keys:
            if k.lower().startswith(base + "-"):
                return k
    return None


def clean_vtt_text(raw: str) -> str:
    txt = re.sub(r"<[^>]+>", "", raw)
    txt = html_lib.unescape(txt)
    txt = re.sub(r"[ \t]+", " ", txt).strip()
    return txt


def parse_vtt_cues(vtt_content: str) -> list[tuple[str, str, str]]:
    cues: list[tuple[str, str, str]] = []
    lines = vtt_content.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    i = 0
    n = len(lines)
    while i < n:
        line = lines[i].strip()
        m = VTT_TS_RE.match(line)
        if not m:
            i += 1
            continue
        h1, m1, s1, ms1, h2, m2, s2, ms2 = m.groups()
        start_srt = f"{int(h1 or 0):02d}:{int(m1):02d}:{int(s1):02d},{int(ms1):03d}"
        end_srt = f"{int(h2 or 0):02d}:{int(m2):02d}:{int(s2):02d},{int(ms2):03d}"
        i += 1
        body_lines: list[str] = []
        while i < n and lines[i].strip() != "":
            cleaned = clean_vtt_text(lines[i])
            if cleaned and (not body_lines or cleaned != body_lines[-1]):
                body_lines.append(cleaned)
            i += 1
        text = " ".join(body_lines).strip()
        if text:
            if cues and cues[-1][2] == text:
                cues[-1] = (cues[-1][0], end_srt, text)
            else:
                cues.append((start_srt, end_srt, text))
    return cues


def try_fetch_official_captions(
    url: str,
    platform: str,
    out_root: Path,
    preferred_lang: str,
    allow_auto_cc: bool = False,
) -> dict[str, Any] | None:
    """Fast-path: downloads official creator-uploaded YouTube captions (or AI auto-captions when
    explicitly requested via --allow-auto-cc) + post metadata into the bundle folder."""
    ytdlp = find_bin("yt-dlp")
    emit("STATUS", "Checking official captions…" if not allow_auto_cc else "Fetching AI captions…")
    emit("PROGRESS", 18)

    lang_code = preferred_lang.strip().lower()
    cmd = [
        ytdlp,
        "--proxy", "",
        "--no-playlist",
        "--skip-download",
        "--dump-single-json",
        "--no-warnings",
    ]
    if platform == "youtube" and lang_code in ("en", "zh"):
        yt_lang = "zh-CN" if lang_code == "zh" else "en"
        cmd += ["--extractor-args", f"youtube:lang={yt_lang}"]
    cmd.append(url)

    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if r.returncode != 0 or not r.stdout.strip():
            return None
        info = json.loads(r.stdout.strip().splitlines()[-1])
    except Exception:
        return None

    subtitles = info.get("subtitles") or {}
    auto_subs = info.get("automatic_captions") or {}
    video_lang = info.get("language") or ""

    used_auto = False
    matched_key = match_official_sub_lang(subtitles, preferred_lang, video_lang)
    source_dict = subtitles
    if not matched_key and allow_auto_cc:
        matched_key = match_official_sub_lang(auto_subs, preferred_lang, video_lang)
        source_dict = auto_subs
        used_auto = True
    if not matched_key:
        return None

    tracks = source_dict.get(matched_key) or []
    if not isinstance(tracks, list) or not tracks:
        return None

    candidates: list[dict[str, Any]] = []
    for ext_pref in ("vtt", "srt"):
        for t in tracks:
            if isinstance(t, dict) and t.get("ext") == ext_pref and t.get("url"):
                candidates.append(t)
                break
    if not candidates:
        return None

    cc_kind = "AI auto" if used_auto else "official"
    emit("STATUS", f"Downloading {cc_kind} {matched_key} captions…")
    emit("PROGRESS", 55)
    raw_text = ""
    cues: list[tuple[str, str, str]] = []
    for cand in candidates:
        for _attempt in range(2):
            try:
                raw_bytes, _ = http_get_bytes(cand["url"], timeout=20)
                text_try = raw_bytes.decode("utf-8", errors="replace")
                parsed_try = parse_vtt_cues(text_try)
                if parsed_try:
                    raw_text = text_try
                    cues = parsed_try
                    break
            except Exception:
                continue
        if cues:
            break
    if not cues:
        return None

    localized_title = None
    if platform == "youtube" and lang_code in ("en", "zh"):
        localized_title = fetch_youtube_localized_title(url, lang_code)

    orig_title = info.get("title") or ""
    display_title = localized_title or orig_title or "youtube_video"
    author = info.get("uploader") or info.get("channel") or ""
    duration_sec = int(float(info.get("duration") or 0))
    caption, hashtags = clean_caption_and_hashtags(info.get("description") or "", info.get("tags") or [])
    stats = {
        "views": info.get("view_count"),
        "likes": info.get("like_count"),
        "comments": info.get("comment_count"),
    }

    bundle_dir = bundle_dir_for(out_root, display_title, fallback="youtube_video")
    txt_path = bundle_dir / "transcript.txt"
    srt_path = bundle_dir / "transcript.srt"
    vtt_path = bundle_dir / "transcript.vtt"

    plain_lines: list[str] = []
    for _, _, text in cues:
        if not plain_lines or plain_lines[-1] != text:
            plain_lines.append(text)
    txt_path.write_text("\n".join(plain_lines).strip() + "\n", encoding="utf-8")

    srt_blocks = [f"{idx}\n{st} --> {en}\n{txt}\n" for idx, (st, en, txt) in enumerate(cues, start=1)]
    srt_path.write_text("\n".join(srt_blocks), encoding="utf-8")

    if raw_text.lstrip().startswith("WEBVTT"):
        vtt_path.write_text(raw_text, encoding="utf-8")
    else:
        vtt_blocks = ["WEBVTT\n"] + [
            f"{st.replace(',', '.')} --> {en.replace(',', '.')}\n{txt}\n"
            for st, en, txt in cues
        ]
        vtt_path.write_text("\n".join(vtt_blocks), encoding="utf-8")

    write_post_bundle_meta(
        bundle_dir,
        platform=platform,
        url=url,
        title=display_title,
        original_title=orig_title,
        author=author,
        channel_url=info.get("channel_url") or info.get("uploader_url") or "",
        caption=caption,
        hashtags=hashtags,
        published_at=format_timestamp(info.get("upload_date")),
        duration_sec=duration_sec,
        stats=stats,
        media_type="captions",
        transcript_file=txt_path.name,
        chapters=info.get("chapters") or [],
    )

    emit("PROGRESS", 100)
    return {
        "ok": True,
        "platform": platform,
        "media_type": "captions",
        "used_official_subs": True,
        "used_auto_cc": used_auto,
        "sub_lang": matched_key,
        "title": display_title,
        "author": author,
        "duration": duration_sec,
        "hashtag_count": len(hashtags),
        "bundle_dir": str(bundle_dir),
        "file_path": str(txt_path),
        "transcript_path": str(txt_path),
    }


# MARK: - Platform Fetchers

def fetch_direct_image(url: str, out_root: Path) -> dict[str, Any]:
    parsed = urllib.parse.urlparse(url)
    stem = sanitize_filename(Path(parsed.path).stem, fallback="image")
    bundle_dir = bundle_dir_for(out_root, stem, fallback="image")
    saved_names = download_images_into_bundle([url], bundle_dir, {"User-Agent": DEFAULT_UA})
    write_post_bundle_meta(
        bundle_dir,
        platform="image",
        url=url,
        title=stem,
        author=parsed.netloc,
        media_type="images",
        media_files=saved_names,
    )
    return {
        "ok": True,
        "platform": "image",
        "media_type": "images",
        "image_count": len(saved_names),
        "title": stem,
        "author": parsed.netloc,
        "duration": 0,
        "bundle_dir": str(bundle_dir),
        "file_path": str(bundle_dir),
    }


def fetch_douyin(url: str, out_root: Path, mode: str, quality: str = "1080") -> dict[str, Any]:
    emit("STATUS", "Resolving Douyin anonymously…")
    from playwright.sync_api import sync_playwright

    detail_data: dict[str, Any] = {}
    media_candidates: list[str] = []

    with sync_playwright() as p:
        context = launch_persistent_stealth_context(p)
        page = context.pages[0] if context.pages else context.new_page()

        def on_response(resp) -> None:
            rurl = resp.url
            if "aweme/v1/web/aweme/detail" in rurl and resp.status == 200 and not detail_data:
                try:
                    j = resp.json()
                    if isinstance(j, dict) and j.get("aweme_detail"):
                        detail_data.update(j["aweme_detail"])
                except Exception:
                    pass
            elif "douyinvod.com" in rurl and resp.status in (200, 206) and ("video/tos" in rurl or ".mp4" in rurl):
                media_candidates.append(rurl)

        page.on("response", on_response)
        try:
            page.goto(url, wait_until="domcontentloaded", timeout=30000)
            for _ in range(18):
                if detail_data:
                    break
                page.wait_for_timeout(400)
            if not detail_data:
                emit("STATUS", "Refreshing anonymous session…")
                page.reload(wait_until="domcontentloaded", timeout=30000)
                for _ in range(20):
                    if detail_data:
                        break
                    page.wait_for_timeout(400)
        finally:
            context.close()

    if not detail_data and not media_candidates:
        raise RuntimeError("Could not resolve Douyin post (link may be expired or private).")

    raw_desc = (detail_data.get("desc") or "").strip()
    extra_tags = [
        te.get("hashtag_name", "")
        for te in (detail_data.get("text_extra") or [])
        if isinstance(te, dict) and te.get("hashtag_name")
    ]
    caption, hashtags = clean_caption_and_hashtags(raw_desc, extra_tags)
    title_seed = re.split(r"[\n#]", caption)[0].strip() or caption or "douyin_post"
    title = sanitize_filename(title_seed, fallback="douyin_post")
    author = (detail_data.get("author") or {}).get("nickname") or ""
    stat_raw = detail_data.get("statistics") or {}
    stats = {
        "likes": stat_raw.get("digg_count"),
        "comments": stat_raw.get("comment_count"),
        "collects": stat_raw.get("collect_count"),
        "shares": stat_raw.get("share_count"),
    }
    published_at = format_timestamp(detail_data.get("create_time"))
    headers = {"User-Agent": DEFAULT_UA, "Referer": "https://www.douyin.com/"}
    bundle_dir = bundle_dir_for(out_root, title, fallback="douyin_post")

    # Photo carousel
    images_arr = detail_data.get("images") or []
    if isinstance(images_arr, list) and len(images_arr) > 0:
        img_urls: list[str] = []
        for item in images_arr:
            if not isinstance(item, dict):
                continue
            ulist = item.get("url_list") or []
            chosen = next((u for u in ulist if ".jpeg" in u.lower() or ".jpg" in u.lower() or ".png" in u.lower()), None)
            if not chosen and ulist:
                chosen = ulist[0]
            if chosen:
                img_urls.append(chosen)
        if img_urls:
            saved_names = download_images_into_bundle(img_urls, bundle_dir, headers)
            md_path, _ = write_post_bundle_meta(
                bundle_dir,
                platform="douyin",
                url=url,
                title=title,
                author=author,
                caption=caption,
                hashtags=hashtags,
                published_at=published_at,
                stats=stats,
                media_type="images",
                media_files=saved_names,
            )
            return {
                "ok": True,
                "platform": "douyin",
                "media_type": "images",
                "image_count": len(saved_names),
                "hashtag_count": len(hashtags),
                "title": title,
                "author": author,
                "duration": 0,
                "bundle_dir": str(bundle_dir),
                "file_path": str(bundle_dir),
                "post_md_path": str(md_path),
            }

    # Video
    video = detail_data.get("video") or {}
    dur_ms = video.get("duration") or 0
    duration_sec = int(dur_ms / 1000) if dur_ms > 1000 else int(dur_ms)
    effective_mode = "audio" if quality == "audio" else mode

    video_urls: list[str] = []
    chosen_w, chosen_h, chosen_fps = int(video.get("width") or 0), int(video.get("height") or 0), 0
    bit_rates = video.get("bit_rate") or []
    if isinstance(bit_rates, list) and bit_rates:
        max_h = int(quality) if quality.isdigit() else 99999
        def br_height(b: dict[str, Any]) -> int:
            pa = b.get("play_addr") or {}
            w = int(pa.get("width") or 0)
            h = int(pa.get("height") or 0)
            return canonical_resolution_tier(w, h)
        def br_fps(b: dict[str, Any]) -> int:
            try:
                return int(round(float(b.get("FPS") or b.get("fps") or 0)))
            except Exception:
                return 0
        matching = [b for b in bit_rates if br_height(b) == 0 or br_height(b) <= max_h]
        pool = matching if matching else bit_rates
        sorted_br = sorted(pool, key=lambda b: (br_height(b), br_fps(b), b.get("bit_rate", 0)), reverse=True)
        if sorted_br:
            pa0 = sorted_br[0].get("play_addr") or {}
            chosen_w = int(pa0.get("width") or chosen_w)
            chosen_h = int(pa0.get("height") or chosen_h)
            chosen_fps = br_fps(sorted_br[0])
        for br in sorted_br:
            for u in ((br.get("play_addr") or {}).get("url_list") or []):
                video_urls.append(u.replace("playwm", "play"))
    for u in ((video.get("play_addr") or {}).get("url_list") or []):
        video_urls.append(u.replace("playwm", "play"))
    video_urls.extend(media_candidates)

    if not video_urls:
        raise RuntimeError("No downloadable Douyin video or images found.")

    emit("TITLE", title)
    emit("STATUS", f"Downloading {title[:32]}…")
    dl_dest = bundle_dir / (f".{title}_tmp.mp4" if effective_mode == "audio" else f"{title}.mp4")
    last_err: Exception | None = None
    for cand_url in video_urls[:5]:
        try:
            download_stream(cand_url, dl_dest, headers)
            last_err = None
            break
        except Exception as exc:
            last_err = exc
    if last_err is not None:
        raise RuntimeError(f"Douyin download failed: {last_err}")

    dest = dl_dest
    if effective_mode == "audio":
        emit("STATUS", "Extracting M4A audio…")
        audio_dest = bundle_dir / f"{title}.m4a"
        ffmpeg = find_bin("ffmpeg")
        try:
            r = subprocess.run(
                [ffmpeg, "-y", "-i", str(dl_dest), "-vn", "-c:a", "aac", "-b:a", "192k", str(audio_dest)],
                capture_output=True, text=True, timeout=120,
            )
            if r.returncode == 0 and audio_dest.exists() and audio_dest.stat().st_size > 1024:
                dl_dest.unlink(missing_ok=True)
                dest = audio_dest
            else:
                final_mp4 = bundle_dir / f"{title}.mp4"
                dl_dest.rename(final_mp4)
                dest = final_mp4
        except Exception:
            final_mp4 = bundle_dir / f"{title}.mp4"
            if dl_dest.exists():
                dl_dest.rename(final_mp4)
            dest = final_mp4

    tech_meta: dict[str, Any] = {}
    if effective_mode != "audio" and chosen_w and chosen_h:
        tech_meta["resolution"] = f"{chosen_w}x{chosen_h}"
    if effective_mode != "audio" and chosen_fps:
        tech_meta["fps"] = chosen_fps
    try:
        tech_meta["file_size"] = format_size_short(dest.stat().st_size)
    except Exception:
        pass

    md_path, _ = write_post_bundle_meta(
        bundle_dir,
        platform="douyin",
        url=url,
        title=title,
        author=author,
        caption=caption,
        hashtags=hashtags,
        published_at=published_at,
        duration_sec=duration_sec,
        stats=stats,
        media_type="audio" if effective_mode == "audio" else "video",
        media_files=[dest.name],
        tech_meta=tech_meta,
    )

    return {
        "ok": True,
        "platform": "douyin",
        "media_type": "audio" if effective_mode == "audio" else "video",
        "hashtag_count": len(hashtags),
        "title": title,
        "author": author,
        "duration": duration_sec,
        "bundle_dir": str(bundle_dir),
        "file_path": str(dest),
        "post_md_path": str(md_path),
    }


def fetch_xiaohongshu_playwright(url: str, out_root: Path, mode: str) -> dict[str, Any]:
    emit("STATUS", "Resolving RedNote / XHS anonymously…")
    from playwright.sync_api import sync_playwright

    note_info: dict[str, Any] = {}
    network_mp4s: list[str] = []
    with sync_playwright() as p:
        context = launch_persistent_stealth_context(p)
        page = context.pages[0] if context.pages else context.new_page()

        def on_resp(resp) -> None:
            rurl = resp.url
            if resp.status in (200, 206) and (".mp4" in rurl) and ("rednotecdn.com" in rurl or "xhscdn.com" in rurl):
                network_mp4s.append(rurl)

        page.on("response", on_resp)
        try:
            page.goto(url, wait_until="domcontentloaded", timeout=30000)
            page.wait_for_timeout(3200)
            state = page.evaluate(
                """() => {
                    try {
                        const s = window.__INITIAL_STATE__;
                        const map = s && s.note && s.note.noteDetailMap ? s.note.noteDetailMap : null;
                        let note = null;
                        if (map) {
                            const keys = Object.keys(map);
                            if (keys.length) note = (map[keys[0]] && map[keys[0]].note) || map[keys[0]];
                        }
                        let videoUrls = [];
                        let imageUrls = [];
                        let tagList = [];
                        if (note) {
                            const v = note.video && note.video.media && note.video.media.stream;
                            if (v) {
                                for (const k of ['h264', 'h265', 'av1']) {
                                    if (Array.isArray(v[k])) {
                                        for (const item of v[k]) {
                                            if (item.masterUrl) videoUrls.push(item.masterUrl);
                                            if (Array.isArray(item.backupUrls)) videoUrls.push(...item.backupUrls);
                                        }
                                    }
                                }
                            }
                            if (Array.isArray(note.imageList)) {
                                for (const im of note.imageList) {
                                    let chosen = '';
                                    if (Array.isArray(im.infoList)) {
                                        const dft = im.infoList.find(x => x.imageScene === 'WB_DFT' && x.url);
                                        if (dft) chosen = dft.url;
                                    }
                                    if (!chosen && im.urlDefault) chosen = im.urlDefault;
                                    if (!chosen && im.url) chosen = im.url;
                                    if (!chosen && im.urlPre) chosen = im.urlPre;
                                    if (chosen) imageUrls.push(chosen);
                                }
                            }
                            if (Array.isArray(note.tagList)) {
                                tagList = note.tagList.map(t => (t && t.name) || '').filter(Boolean);
                            }
                        }
                        if (!imageUrls.length) {
                            const domImgs = Array.from(document.querySelectorAll('.swiper-slide:not(.swiper-slide-duplicate) img, .note-slider-img img, img'))
                                .map(i => i.src || i.getAttribute('data-src') || '')
                                .filter(u => (u.includes('sns-web') || u.includes('sns-webpic') || u.includes('notes_pre_post')) && !u.includes('avatar'));
                            imageUrls = Array.from(new Set(domImgs));
                        }
                        const inter = (note && note.interactInfo) || {};
                        return {
                            noteType: (note && note.type) || '',
                            title: (note && note.title) || '',
                            desc: (note && note.desc) || '',
                            author: (note && note.user && note.user.nickname) || '',
                            time: (note && (note.time || note.lastUpdateTime)) || 0,
                            duration: (note && note.video && note.video.capa && note.video.capa.duration) || 0,
                            stats: {
                                likes: inter.likedCount || '',
                                collects: inter.collectedCount || '',
                                comments: inter.commentCount || '',
                                shares: inter.shareCount || ''
                            },
                            tagList,
                            videoUrls,
                            imageUrls
                        };
                    } catch (e) { return null; }
                }"""
            )
            if isinstance(state, dict):
                note_info = state
            if not note_info.get("title"):
                note_info["title"] = re.sub(r"\s*[-–—]\s*(rednote|小红书).*$", "", page.title() or "", flags=re.I).strip()
        finally:
            context.close()

    referer = "https://www.rednote.com/" if "rednote.com" in url.lower() else "https://www.xiaohongshu.com/"
    headers = {"User-Agent": DEFAULT_UA, "Referer": referer}

    raw_title = (note_info.get("title") or "").strip()
    raw_desc = (note_info.get("desc") or "").strip()
    caption, hashtags = clean_caption_and_hashtags(raw_desc, note_info.get("tagList") or [])
    display_title = raw_title or (caption.splitlines()[0] if caption else "") or "rednote_post"
    safe_title = sanitize_filename(display_title, fallback="rednote_post")
    author = note_info.get("author") or ""
    duration_sec = int(note_info.get("duration") or 0)
    published_at = format_timestamp(note_info.get("time"))
    stats = note_info.get("stats") or {}

    # 1. Video note
    video_urls = list(note_info.get("videoUrls") or []) + network_mp4s
    dedup_videos: list[str] = []
    for u in video_urls:
        if not u:
            continue
        https_u = "https://" + u[len("http://"):] if u.startswith("http://") else u
        if https_u not in dedup_videos:
            dedup_videos.append(https_u)
        if u != https_u and u not in dedup_videos:
            dedup_videos.append(u)

    if dedup_videos:
        bundle_dir = bundle_dir_for(out_root, safe_title, fallback="rednote_video")
        emit("TITLE", display_title)
        emit("STATUS", f"Downloading {safe_title[:32]}…")
        dest = bundle_dir / f"{safe_title}.mp4"
        last_err: Exception | None = None
        for cand in dedup_videos[:6]:
            try:
                download_stream(cand, dest, headers)
                last_err = None
                break
            except Exception as exc:
                last_err = exc
        if last_err is not None:
            raise RuntimeError(f"RedNote/XHS video download failed: {last_err}")

        md_path, _ = write_post_bundle_meta(
            bundle_dir,
            platform="rednote",
            url=url,
            title=display_title,
            author=author,
            caption=caption,
            hashtags=hashtags,
            published_at=published_at,
            duration_sec=duration_sec,
            stats=stats,
            media_type="video",
            media_files=[dest.name],
        )
        return {
            "ok": True,
            "platform": "rednote",
            "media_type": "video",
            "hashtag_count": len(hashtags),
            "title": display_title,
            "author": author,
            "duration": duration_sec,
            "bundle_dir": str(bundle_dir),
            "file_path": str(dest),
            "post_md_path": str(md_path),
        }

    # 2. Image / Carousel note
    image_urls = list(note_info.get("imageUrls") or [])
    if image_urls:
        bundle_dir = bundle_dir_for(out_root, safe_title, fallback="rednote_photos")
        saved_names = download_images_into_bundle(image_urls, bundle_dir, headers)
        md_path, _ = write_post_bundle_meta(
            bundle_dir,
            platform="rednote",
            url=url,
            title=display_title,
            author=author,
            caption=caption,
            hashtags=hashtags,
            published_at=published_at,
            stats=stats,
            media_type="images",
            media_files=saved_names,
        )
        return {
            "ok": True,
            "platform": "rednote",
            "media_type": "images",
            "image_count": len(saved_names),
            "hashtag_count": len(hashtags),
            "title": display_title,
            "author": author,
            "duration": 0,
            "bundle_dir": str(bundle_dir),
            "file_path": str(bundle_dir),
            "post_md_path": str(md_path),
        }

    raise RuntimeError(
        "Could not load RedNote/XHS post (paste the full share link including ?xsec_token=… if login-gated)."
    )


def has_audio_stream(file_path: str) -> bool:
    ffprobe = find_bin("ffprobe")
    if not os.path.isfile(ffprobe):
        return True
    try:
        r = subprocess.run(
            [
                ffprobe,
                "-v", "error",
                "-select_streams", "a",
                "-show_entries", "stream=codec_type",
                "-of", "csv=p=0",
                file_path,
            ],
            capture_output=True,
            text=True,
            timeout=15,
        )
        return "audio" in (r.stdout or "").lower()
    except Exception:
        return True


def fetch_ytdlp(
    url: str,
    platform: str,
    out_root: Path,
    mode: str,
    preferred_lang: str = "en",
    quality: str = "1080",
    allow_auto_cc: bool = False,
) -> dict[str, Any]:
    # Support "audio" selected directly from the Resolution dropdown (Audio Only M4A)
    effective_mode = "audio" if quality == "audio" else mode

    # Fast-path: YouTube official (or explicitly requested AI auto) captions skip audio download & ASR
    if mode == "audio" and platform == "youtube":
        sub_res = try_fetch_official_captions(url, platform, out_root, preferred_lang, allow_auto_cc=allow_auto_cc)
        if sub_res is not None:
            return sub_res
        emit("STATUS", "No official captions · downloading audio…")

    ytdlp = find_bin("yt-dlp")
    ffmpeg = find_bin("ffmpeg")
    out_root.mkdir(parents=True, exist_ok=True)
    emit("STATUS", f"Fetching from {platform.capitalize()}…")

    # Stage inside a clean temp subfolder first, then move into the deterministic <Title>/ bundle folder
    stage_dir = out_root / f".siphon_stage_{os.getpid()}"
    stage_dir.mkdir(parents=True, exist_ok=True)

    lang_code = preferred_lang.strip().lower()
    use_lang_filter = bool(lang_code and lang_code != "original")
    localized_title: str | None = None
    if platform == "youtube" and lang_code in ("en", "zh"):
        localized_title = fetch_youtube_localized_title(url, lang_code)

    if localized_title:
        emit("TITLE", localized_title)
        safe_stem = sanitize_filename(localized_title, fallback="video")
        out_tmpl = str(stage_dir / f"{safe_stem}.%(ext)s")
    else:
        out_tmpl = str(stage_dir / "%(title).80B.%(ext)s")

    cmd = [
        ytdlp,
        "--proxy", "",
        "--no-playlist",
        "--progress",
        "--newline",
        "--windows-filenames",
        "--write-info-json",
        "--socket-timeout", "20",
        "--retries", "10",
        "--fragment-retries", "10",
        "--extractor-retries", "3",
        "--concurrent-fragments", "12",
        "--http-chunk-size", "10M",
        "--buffer-size", "32K",
        "--ffmpeg-location", os.path.dirname(ffmpeg),
        "-o", out_tmpl,
        "--print", "after_move:FINAL_PATH:%(filepath)s",
        "--print", "before_dl:META_TITLE:%(title)s",
        "--print", "before_dl:META_AUTHOR:%(uploader)s",
        "--print", "before_dl:META_DURATION:%(duration)s",
    ]

    if platform == "youtube" and lang_code in ("en", "zh"):
        yt_lang = "zh-CN" if lang_code == "zh" else "en"
        cmd += ["--extractor-args", f"youtube:lang={yt_lang}"]

    if effective_mode == "audio":
        if use_lang_filter:
            fmt = f"ba[language^={lang_code}][ext=m4a]/ba[language^={lang_code}]/bestaudio[ext=m4a]/bestaudio/best"
        else:
            fmt = "ba[format_note*=original][ext=m4a]/ba[format_note*=original]/bestaudio[ext=m4a]/bestaudio/best"
        cmd += ["-f", fmt, "-x", "--audio-format", "m4a"]
    else:
        h_cap = quality_cap_filter(quality)
        # Prioritize exact resolution -> HDR10/HLG -> highest FPS -> QuickTime-native H.265/H.264 on SDR -> MP4+M4A
        cmd += ["-S", "res,hdr:12,fps,vcodec:h265,ext:mp4:m4a"]
        if use_lang_filter:
            fmt = (
                f"bv*{h_cap}+ba[language^={lang_code}][ext=m4a]/"
                f"bv*{h_cap}+ba[language^={lang_code}]/"
                f"bv*{h_cap}+ba[ext=m4a]/"
                f"bv*{h_cap}+ba/"
                f"b{h_cap}[ext=mp4]/b{h_cap}/b"
            )
        else:
            fmt = (
                f"bv*{h_cap}+ba[format_note*=original][ext=m4a]/"
                f"bv*{h_cap}+ba[format_note*=original]/"
                f"bv*{h_cap}+ba[ext=m4a]/"
                f"bv*{h_cap}+ba/"
                f"b{h_cap}[ext=mp4]/b{h_cap}/b"
            )
        cmd += ["-f", fmt, "--merge-output-format", "mp4"]
    cmd.append(url)

    pct_re = re.compile(r"\[download\]\s+(\d+(?:\.\d+)?)%")
    frag_re = re.compile(r"\(frag\s+(\d+)/(\d+)\)")
    spd_re = re.compile(r"\bat\s+([\d.]+)\s*(KiB|MiB|GiB|KB|MB|GB)/s", re.I)
    staged_path = ""
    raw_title = ""
    author = ""
    duration_sec = 0
    err_lines: list[str] = []
    warn_lines: list[str] = []
    stream_idx = 0
    is_two_stream = (effective_mode == "video")
    last_emitted_pct = -1
    last_emit_ts = 0.0

    proc: subprocess.Popen | None = None
    prev_sigterm = signal.getsignal(signal.SIGTERM)

    def _on_sigterm(_signum, _frame):
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
            except Exception:
                pass
        shutil.rmtree(stage_dir, ignore_errors=True)
        sys.exit(143)

    signal.signal(signal.SIGTERM, _on_sigterm)

    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )
        assert proc.stdout is not None
        for line in proc.stdout:
            s = line.strip()
            if not s:
                continue
            if s.startswith("FINAL_PATH:"):
                staged_path = s[len("FINAL_PATH:"):].strip()
            elif s.startswith("META_TITLE:"):
                raw_title = s[len("META_TITLE:"):].strip()
                if raw_title and not localized_title:
                    emit("TITLE", raw_title)
            elif s.startswith("META_AUTHOR:"):
                author = s[len("META_AUTHOR:"):].strip()
            elif s.startswith("META_DURATION:"):
                try:
                    duration_sec = int(float(s[len("META_DURATION:"):].strip()))
                except Exception:
                    pass
            elif s.startswith("[download] Destination:"):
                stream_idx += 1
                if is_two_stream:
                    if stream_idx == 1:
                        emit("STATUS", f"Downloading video from {platform.capitalize()}…")
                    else:
                        emit("STATUS", "Downloading audio track…")
            elif s.startswith("[Merger]") or s.startswith("[ExtractAudio]"):
                emit("STATUS", "Merging audio & video…")
                if last_emitted_pct < 96:
                    emit("PROGRESS", 96)
                    last_emitted_pct = 96
            else:
                fm = frag_re.search(s)
                m = pct_re.search(s)
                raw_pct: float | None = None
                if fm:
                    # HLS native reports bogus `100.0% of ~1.00KiB (frag 0/1657)` on init segment;
                    # always compute true monotonic progress from actual fragment index!
                    f_cur = int(fm.group(1))
                    f_tot = int(fm.group(2))
                    if f_tot > 0:
                        raw_pct = min(100.0, max(0.0, (float(f_cur) / float(f_tot)) * 100.0))
                elif m:
                    raw_pct = float(m.group(1))
                if raw_pct is not None:
                    if is_two_stream:
                        if stream_idx <= 1:
                            mapped = int(1 + raw_pct * 0.89)
                        else:
                            mapped = int(90 + raw_pct * 0.05)
                    else:
                        mapped = int(1 + raw_pct * 0.94)
                    mapped = min(95, max(1, mapped))
                    now = time.monotonic()
                    spd_str = ""
                    sm = spd_re.search(s)
                    if sm:
                        val = float(sm.group(1))
                        unit = sm.group(2).upper().replace("IB", "B")
                        spd_str = f"{val:.0f} {unit}/s" if val >= 10 else f"{val:.1f} {unit}/s"
                    if mapped > last_emitted_pct or (spd_str and now - last_emit_ts >= 1.0 and mapped >= last_emitted_pct):
                        emit("PROGRESS", f"{mapped}|{spd_str}" if spd_str else mapped)
                        last_emitted_pct = mapped
                        last_emit_ts = now
                elif "ERROR:" in s:
                    detail = s.split("ERROR:", 1)[1].strip()
                    err_lines.append(detail or "Connection timed out or dropped by server — please retry.")
                elif "WARNING:" in s:
                    warn_lines.append(s)

        rc = proc.wait()
        if rc != 0 or not staged_path or not os.path.exists(staged_path):
            msg = err_lines[-1] if err_lines else (warn_lines[-1] if warn_lines else f"yt-dlp exited with code {rc}")
            raise RuntimeError(msg)

        # Read rich metadata from yt-dlp's .info.json (zero extra network requests!)
        info_data: dict[str, Any] = {}
        info_files = list(stage_dir.glob("*.info.json"))
        if info_files:
            try:
                info_data = json.loads(info_files[0].read_text(encoding="utf-8"))
            except Exception:
                info_data = {}

        orig_title = info_data.get("title") or raw_title or Path(staged_path).stem
        display_title = localized_title or orig_title
        safe_title = sanitize_filename(display_title, fallback="video")
        final_author = (info_data.get("uploader") or info_data.get("channel") or ("" if author == "NA" else author)).strip()
        final_dur = int(float(info_data.get("duration") or duration_sec or 0))
        caption, hashtags = clean_caption_and_hashtags(
            info_data.get("description") or "",
            info_data.get("tags") or [],
        )
        stats = {
            "views": info_data.get("view_count"),
            "likes": info_data.get("like_count"),
            "comments": info_data.get("comment_count"),
        }
        published_at = format_timestamp(info_data.get("upload_date") or info_data.get("timestamp"))

        bundle_dir = bundle_dir_for(out_root, safe_title, fallback="video")
        src_file = Path(staged_path)
        dest_file = bundle_dir / f"{safe_title}{src_file.suffix}"
        if dest_file.exists():
            dest_file.unlink()
        shutil.move(str(src_file), str(dest_file))

        if effective_mode == "video" and not has_audio_stream(str(dest_file)):
            emit("STATUS", "Warning: source video has no audio stream")

        # Extract rich technical metadata from yt-dlp .info.json + saved file size
        tech_meta: dict[str, Any] = {}
        if effective_mode == "video":
            w = int(info_data.get("width") or 0)
            h = int(info_data.get("height") or 0)
            if w and h:
                tech_meta["resolution"] = f"{w}x{h}"
            fps_val = info_data.get("fps")
            if fps_val:
                try:
                    tech_meta["fps"] = int(round(float(fps_val)))
                except Exception:
                    pass
            dyn = (info_data.get("dynamic_range") or "").strip()
            if dyn and dyn.upper() != "SDR":
                tech_meta["dynamic_range"] = dyn
            vcodec = (info_data.get("vcodec") or "").strip()
            if vcodec and vcodec != "none":
                tech_meta["vcodec"] = vcodec.split(".")[0]
        try:
            tech_meta["file_size"] = format_size_short(dest_file.stat().st_size)
        except Exception:
            pass

        md_path, _ = write_post_bundle_meta(
            bundle_dir,
            platform=platform,
            url=url,
            title=display_title,
            original_title=orig_title,
            author=final_author,
            channel_url=(info_data.get("channel_url") or info_data.get("uploader_url") or ""),
            caption=caption,
            hashtags=hashtags,
            published_at=published_at,
            duration_sec=final_dur,
            stats=stats,
            media_type="audio" if effective_mode == "audio" else "video",
            media_files=[dest_file.name],
            tech_meta=tech_meta,
            chapters=info_data.get("chapters") or [],
        )

        emit("PROGRESS", 100)
        return {
            "ok": True,
            "platform": platform,
            "media_type": "audio" if effective_mode == "audio" else "video",
            "hashtag_count": len(hashtags),
            "title": display_title,
            "author": final_author,
            "duration": final_dur,
            "bundle_dir": str(bundle_dir),
            "file_path": str(dest_file),
            "post_md_path": str(md_path),
        }
    finally:
        signal.signal(signal.SIGTERM, prev_sigterm)
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
            except Exception:
                pass
        shutil.rmtree(stage_dir, ignore_errors=True)


# MARK: - Dynamic Media Probe (Resolutions, Audio Tracks & Official Captions)

LANG_NAMES: dict[str, str] = {
    "en": "English",
    "zh": "Chinese",
    "zh-cn": "Chinese",
    "zh-hans": "Chinese",
    "zh-hant": "Chinese (Trad)",
    "zh-tw": "Chinese (TW)",
    "zh-hk": "Chinese (HK)",
    "ar": "Arabic",
    "ja": "Japanese",
    "ko": "Korean",
    "es": "Spanish",
    "fr": "French",
    "de": "German",
    "pt": "Portuguese",
    "ru": "Russian",
    "it": "Italian",
    "hi": "Hindi",
    "id": "Indonesian",
    "th": "Thai",
    "vi": "Vietnamese",
    "tr": "Turkish",
    "pl": "Polish",
    "bn": "Bengali",
    "ur": "Urdu",
    "nl": "Dutch",
    "uk": "Ukrainian",
}


def human_lang_name(code: str) -> str:
    low = (code or "").strip().lower()
    if low in LANG_NAMES:
        return LANG_NAMES[low]
    base = low.split("-")[0]
    if base in LANG_NAMES:
        return LANG_NAMES[base]
    return low.upper() if low else "Original"


TIER_LONG_EDGE: dict[int, int] = {
    2160: 3840,
    1440: 2560,
    1080: 1920,
    720: 1280,
    576: 1024,
    540: 960,
    480: 854,
    360: 640,
    240: 426,
}


def quality_cap_filter(quality: str) -> str:
    """Returns a yt-dlp dimension filter that handles 16:9, ultrawide 21:9 (e.g. 3840x1612 = 4K),
    and vertical 9:16 (e.g. 1080x1920 = 1080p) accurately."""
    if not quality.isdigit():
        return ""
    q = int(quality)
    long_edge = TIER_LONG_EDGE.get(q)
    if long_edge:
        # Allow a tiny +16px tolerance for odd-cropped encodes while excluding the next tier up
        lim = long_edge + 16
        return f"[width<={lim}][height<={lim}]"
    return f"[height<={q}]"


def canonical_resolution_tier(w: int, h: int, format_note: str = "") -> int:
    """Maps a video stream's dimensions or format_note to its standard resolution tier (2160, 1440, 1080, ...).
    Handles ultrawide 21:9 cinema streams (3840x1612 -> 2160p 4K) and vertical 9:16 (1080x1920 -> 1080p)."""
    # 1. Trust explicit platform tier labels like "2160p HDR", "1440p60", "1080p" when present
    m = re.search(r"\b(2160|1440|1080|720|576|540|480|360|240)p", format_note or "", re.I)
    if m:
        return int(m.group(1))
    # 2. Otherwise infer from the long edge (works for 16:9, 21:9 ultrawide, and 9:16 vertical!)
    long_edge = max(w, h)
    if long_edge >= 3700:
        return 2160
    if long_edge >= 2450:
        return 1440
    if long_edge >= 1840:
        return 1080
    if long_edge >= 1220:
        return 720
    if long_edge >= 1000:
        return 576
    if long_edge >= 900:
        return 540
    if long_edge >= 800:
        return 480
    if long_edge >= 600:
        return 360
    if long_edge >= 400:
        return 240
    short_edge = min(w, h) if (w and h) else long_edge
    return normalize_height_bucket(short_edge)


def resolution_label(h: int, is_hdr: bool = False, fps: int = 0, est_bytes: int = 0) -> str:
    hdr = " HDR" if is_hdr else ""
    if h >= 2160:
        base = f"4K{hdr}"
    elif h >= 1440:
        base = f"2K{hdr}"
    else:
        base = f"{h}p{hdr}"
    parts = [base]
    if fps and fps > 0:
        parts.append(f"{fps}fps")
    sz = format_size_short(est_bytes)
    if sz:
        parts.append(sz)
    return " · ".join(parts)


def normalize_height_bucket(h: int) -> int:
    # Snap near-standard heights (e.g. 1072 -> 1080, 718 -> 720, 478 -> 480) cleanly
    for std in (2160, 1440, 1080, 720, 540, 480, 360):
        if abs(h - std) <= 24:
            return std
    return h


def probe_ytdlp(url: str, platform: str, preferred_lang: str = "en") -> dict[str, Any]:
    ytdlp = find_bin("yt-dlp")
    cmd = [
        ytdlp,
        "--proxy", "",
        "--no-playlist",
        "--skip-download",
        "--dump-single-json",
        "--no-warnings",
    ]
    if platform == "youtube" and preferred_lang in ("en", "zh"):
        yt_lang = "zh-CN" if preferred_lang == "zh" else "en"
        cmd += ["--extractor-args", f"youtube:lang={yt_lang}"]
    cmd.append(url)

    r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    if r.returncode != 0 or not r.stdout.strip():
        err = (r.stderr or "").strip().splitlines()
        raise RuntimeError(err[-1] if err else f"Could not inspect {platform} link.")
    info = json.loads(r.stdout.strip().splitlines()[-1])

    localized_title = None
    if platform == "youtube" and preferred_lang in ("en", "zh"):
        localized_title = fetch_youtube_localized_title(url, preferred_lang)
    title = localized_title or info.get("title") or platform.capitalize()
    author = info.get("uploader") or info.get("channel") or ""
    duration_sec = int(float(info.get("duration") or 0))

    # Extract REAL available video resolutions (descending, deduplicated, ultrawide, HDR, FPS & file-size aware)
    # Match `-S "res,hdr:12,fps,ext:mp4:m4a"` selection priority so estimated file size matches actual download!
    tier_best: dict[int, dict[str, Any]] = {}
    audio_map: dict[str, dict[str, Any]] = {}
    best_audio_score: tuple[int, float, int] = (-1, -1.0, 0)
    best_audio_bytes = 0
    global_max_fps = 0
    global_is_hdr = False

    formats = info.get("formats") or []
    for f in formats:
        if not isinstance(f, dict):
            continue
        vcodec = f.get("vcodec") or "none"
        acodec = f.get("acodec") or "none"
        ext = (f.get("ext") or "").lower()
        est_b = estimate_format_bytes(f, float(duration_sec))

        if vcodec != "none":
            w = int(f.get("width") or 0)
            h = int(f.get("height") or 0)
            fnote = f.get("format_note") or ""
            dyn = (f.get("dynamic_range") or "").upper()
            is_hdr = ("HDR" in fnote.upper()) or (dyn != "" and dyn != "SDR")
            try:
                fps_int = int(round(float(f.get("fps") or 0)))
            except Exception:
                fps_int = 0
            tier = canonical_resolution_tier(w, h, fnote)
            if tier >= 240:
                if fps_int > global_max_fps:
                    global_max_fps = fps_int
                if is_hdr:
                    global_is_hdr = True
                # Rank matching `-S "res,hdr:12,fps,vcodec:h265,ext:mp4:m4a"`:
                # HDR > FPS > QuickTime-native H.265/H.264 on SDR > MP4 container > bitrate/size
                vc_low = vcodec.lower()
                is_qt_codec = vc_low.startswith(("hvc1", "hev1", "avc1", "h264", "h265"))
                score = (1 if is_hdr else 0, fps_int, 1 if is_qt_codec else 0, 1 if ext == "mp4" else 0, est_b)
                prev = tier_best.get(tier)
                if prev is None or score > prev["score"]:
                    tier_best[tier] = {
                        "score": score,
                        "is_hdr": is_hdr,
                        "fps": fps_int,
                        "v_bytes": est_b,
                        "needs_audio": (acodec == "none"),
                    }
                else:
                    if is_hdr:
                        prev["is_hdr"] = True
                    if fps_int > prev["fps"]:
                        prev["fps"] = fps_int

        if acodec != "none":
            if vcodec == "none":
                abr = float(f.get("abr") or f.get("tbr") or 0.0)
                a_score = (1 if ext == "m4a" else 0, abr, est_b)
                if a_score > best_audio_score:
                    best_audio_score = a_score
                    best_audio_bytes = est_b
            lang_raw = (f.get("language") or "").strip().lower()
            fnote = (f.get("format_note") or "").lower()
            is_orig = ("original" in fnote) or ("default" in fnote)
            if lang_raw:
                base = lang_raw.split("-")[0]
                if base not in audio_map:
                    audio_map[base] = {
                        "code": base,
                        "label": human_lang_name(lang_raw),
                        "is_original": is_orig,
                    }
                elif is_orig:
                    audio_map[base]["is_original"] = True

    # Only display FPS per dropdown row when frame rate actually varies across resolutions
    # (e.g. 60fps on 720p+ vs 30fps on 480p-); otherwise show FPS once in the bottom summary line.
    distinct_fps = {tb["fps"] for tb in tier_best.values() if tb["fps"] > 0}
    fps_varies = len(distinct_fps) > 1

    resolutions: list[dict[str, Any]] = []
    for h in sorted(tier_best.keys(), reverse=True):
        tb = tier_best[h]
        total_b = tb["v_bytes"] + (best_audio_bytes if (tb["v_bytes"] > 0 and tb["needs_audio"]) else 0)
        resolutions.append({
            "id": str(h),
            "label": resolution_label(h, tb["is_hdr"], tb["fps"] if fps_varies else 0, total_b),
            "fps": tb["fps"],
            "is_hdr": tb["is_hdr"],
            "est_bytes": total_b,
        })

    # Always append Audio Only (M4A) right inside the Resolution dropdown for 1-click extraction
    audio_sz = format_size_short(best_audio_bytes)
    resolutions.append({
        "id": "audio",
        "label": f"Audio Only (M4A) · {audio_sz}" if audio_sz else "Audio Only (M4A)",
        "fps": 0,
        "is_hdr": False,
        "est_bytes": best_audio_bytes,
    })

    # Official creator-uploaded subtitles
    subtitles = info.get("subtitles") or {}
    sub_bases: set[str] = set()
    caption_langs: list[str] = []
    if isinstance(subtitles, dict):
        for k in subtitles.keys():
            if not k or k.lower().startswith("live_chat"):
                continue
            base = k.lower().split("-")[0]
            if base not in sub_bases:
                sub_bases.add(base)
                caption_langs.append(base)

    # Video native language
    vlang = (info.get("language") or "").strip().lower().split("-")[0]
    if vlang and vlang in audio_map and not any(v["is_original"] for v in audio_map.values()):
        audio_map[vlang]["is_original"] = True

    # AI Auto-Generated Captions (filtered to avoid 150+ auto-translate clones!)
    auto_subs = info.get("automatic_captions") or {}
    auto_bases: list[str] = []
    auto_base_set: set[str] = set()
    if isinstance(auto_subs, dict):
        valid_auto_keys = [k for k in auto_subs.keys() if k and not k.lower().startswith("live_chat")]
        # Detect native `*-orig` speech tracks first
        orig_auto_bases: list[str] = []
        for k in valid_auto_keys:
            if k.lower().endswith("-orig"):
                b = k.lower().split("-")[0]
                if b not in orig_auto_bases:
                    orig_auto_bases.append(b)
        if len(valid_auto_keys) <= 6:
            cand_bases = orig_auto_bases + [k.lower().split("-")[0] for k in valid_auto_keys]
        else:
            # Keep native `*-orig`, video native lang, English, and Chinese (skip 150+ machine translations)
            allowed = set(orig_auto_bases) | {"en", "zh"}
            if vlang:
                allowed.add(vlang)
            cand_bases = orig_auto_bases + [
                k.lower().split("-")[0]
                for k in valid_auto_keys
                if k.lower().split("-")[0] in allowed
            ]
        for b in cand_bases:
            if b and b not in auto_base_set:
                auto_base_set.add(b)
                auto_bases.append(b)

    # Build clean 3-section audio_langs list:
    # 1. Audio tracks (with Official CC badge if available; otherwise MLX/Cloud ASR)
    # 2. Additional Official Captions (every remaining creator subtitle language)
    # 3. AI Auto Captions (explicit opt-in fast path via --allow-auto-cc)
    audio_langs: list[dict[str, Any]] = []
    if audio_map:
        def sort_key(item: dict[str, Any]) -> tuple[int, str]:
            c = item["code"]
            if c == "en":
                return (0, c)
            if c == "zh":
                return (1, c)
            if item["is_original"]:
                return (2, c)
            return (3, item["label"])

        for item in sorted(audio_map.values(), key=sort_key):
            c = item["code"]
            has_cc = c in sub_bases
            has_auto = c in auto_base_set
            lbl = f"{item['label']} (Orig)" if item["is_original"] else item["label"]
            audio_langs.append({
                "code": "original" if (item["is_original"] and len(audio_map) == 1) else c,
                "label": lbl,
                "section": "audio",
                "is_original": item["is_original"],
                "has_official_cc": has_cc,
                "has_auto_cc": has_auto,
                "use_auto_cc": False,
            })
    else:
        orig_label = f"{human_lang_name(vlang)} (Orig)" if vlang else "Original"
        audio_langs.append({
            "code": "original",
            "label": orig_label,
            "section": "audio",
            "is_original": True,
            "has_official_cc": bool(vlang and vlang in sub_bases),
            "has_auto_cc": bool(vlang and vlang in auto_base_set),
            "use_auto_cc": False,
        })

    # Section 2: ALL additional official caption languages not already represented as audio tracks
    covered_official = {a["code"] for a in audio_langs if a["has_official_cc"]}
    if vlang and any(a["code"] == "original" and a["has_official_cc"] for a in audio_langs):
        covered_official.add(vlang)
    extra_official = [c for c in caption_langs if c not in covered_official]
    extra_official.sort(key=lambda c: (0 if c == "en" else (1 if c == "zh" else 2), human_lang_name(c)))
    for cc_code in extra_official:
        audio_langs.append({
            "code": cc_code,
            "label": human_lang_name(cc_code),
            "section": "official_cc",
            "is_original": False,
            "has_official_cc": True,
            "has_auto_cc": cc_code in auto_base_set,
            "use_auto_cc": False,
        })

    # Section 3: AI Auto-Generated Captions (explicit opt-in so user can choose Auto CC ⚡ vs MLX/Cloud ASR)
    for auto_code in auto_bases:
        audio_langs.append({
            "code": auto_code,
            "label": f"{human_lang_name(auto_code)} · Auto CC",
            "section": "auto_cc",
            "is_original": False,
            "has_official_cc": False,
            "has_auto_cc": True,
            "use_auto_cc": True,
        })

    _, hashtags = clean_caption_and_hashtags(info.get("description") or "", info.get("tags") or [])
    chapters = info.get("chapters") or []
    return {
        "ok": True,
        "probe": True,
        "platform": platform,
        "media_type": "video",
        "title": title,
        "author": author,
        "duration": duration_sec,
        "max_fps": global_max_fps,
        "is_hdr": global_is_hdr,
        "chapter_count": len(chapters) if isinstance(chapters, list) else 0,
        "views": int(info.get("view_count") or 0),
        "image_count": 0,
        "hashtag_count": len(hashtags),
        "resolutions": resolutions,
        "audio_langs": audio_langs,
        "caption_langs": caption_langs,
        "auto_caption_langs": auto_bases,
    }


def probe_douyin(url: str) -> dict[str, Any]:
    from playwright.sync_api import sync_playwright

    detail_data: dict[str, Any] = {}
    with sync_playwright() as p:
        context = launch_persistent_stealth_context(p)
        page = context.pages[0] if context.pages else context.new_page()

        def on_response(resp) -> None:
            if "aweme/v1/web/aweme/detail" in resp.url and resp.status == 200 and not detail_data:
                try:
                    j = resp.json()
                    if isinstance(j, dict) and j.get("aweme_detail"):
                        detail_data.update(j["aweme_detail"])
                except Exception:
                    pass

        page.on("response", on_response)
        try:
            page.goto(url, wait_until="domcontentloaded", timeout=25000)
            for _ in range(16):
                if detail_data:
                    break
                page.wait_for_timeout(350)
            if not detail_data:
                page.reload(wait_until="domcontentloaded", timeout=25000)
                for _ in range(16):
                    if detail_data:
                        break
                    page.wait_for_timeout(350)
        finally:
            context.close()

    if not detail_data:
        raise RuntimeError("Could not inspect Douyin link.")

    raw_desc = (detail_data.get("desc") or "").strip()
    extra_tags = [
        te.get("hashtag_name", "")
        for te in (detail_data.get("text_extra") or [])
        if isinstance(te, dict) and te.get("hashtag_name")
    ]
    caption, hashtags = clean_caption_and_hashtags(raw_desc, extra_tags)
    title = re.split(r"[\n#]", caption)[0].strip() or caption or "Douyin Post"
    author = (detail_data.get("author") or {}).get("nickname") or ""
    images_arr = detail_data.get("images") or []
    if isinstance(images_arr, list) and len(images_arr) > 0:
        return {
            "ok": True,
            "probe": True,
            "platform": "douyin",
            "media_type": "images",
            "title": title,
            "author": author,
            "duration": 0,
            "image_count": len(images_arr),
            "hashtag_count": len(hashtags),
            "resolutions": [],
            "audio_langs": [],
            "caption_langs": [],
        }

    video = detail_data.get("video") or {}
    dur_ms = video.get("duration") or 0
    duration_sec = int(dur_ms / 1000) if dur_ms > 1000 else int(dur_ms)
    tier_best: dict[int, dict[str, Any]] = {}
    global_max_fps = 0
    for br in (video.get("bit_rate") or []):
        if not isinstance(br, dict):
            continue
        pa = br.get("play_addr") or {}
        w = int(pa.get("width") or 0)
        h = int(pa.get("height") or 0)
        tier = canonical_resolution_tier(w, h)
        try:
            fps_int = int(round(float(br.get("FPS") or br.get("fps") or 0)))
        except Exception:
            fps_int = 0
        sz = int(pa.get("data_size") or 0)
        if tier >= 240:
            if fps_int > global_max_fps:
                global_max_fps = fps_int
            score = (fps_int, int(br.get("bit_rate") or 0), sz)
            prev = tier_best.get(tier)
            if prev is None or score > prev["score"]:
                tier_best[tier] = {"score": score, "fps": fps_int, "bytes": sz}
            elif fps_int > prev["fps"]:
                prev["fps"] = fps_int
    if not tier_best:
        w = int(video.get("width") or 0)
        h = int(video.get("height") or 0)
        tier = canonical_resolution_tier(w, h)
        sz = int((video.get("play_addr") or {}).get("data_size") or 0)
        if tier >= 240:
            tier_best[tier] = {"score": (0, 0, sz), "fps": 0, "bytes": sz}

    distinct_fps = {tb["fps"] for tb in tier_best.values() if tb["fps"] > 0}
    fps_varies = len(distinct_fps) > 1
    resolutions = [
        {
            "id": str(h),
            "label": resolution_label(h, False, tier_best[h]["fps"] if fps_varies else 0, tier_best[h]["bytes"]),
            "fps": tier_best[h]["fps"],
            "is_hdr": False,
            "est_bytes": tier_best[h]["bytes"],
        }
        for h in sorted(tier_best.keys(), reverse=True)
    ]
    resolutions.append({
        "id": "audio",
        "label": "Audio Only (M4A)",
        "fps": 0,
        "is_hdr": False,
        "est_bytes": 0,
    })

    return {
        "ok": True,
        "probe": True,
        "platform": "douyin",
        "media_type": "video",
        "title": title,
        "author": author,
        "duration": duration_sec,
        "max_fps": global_max_fps,
        "is_hdr": False,
        "chapter_count": 0,
        "image_count": 0,
        "hashtag_count": len(hashtags),
        "resolutions": resolutions,
        "audio_langs": [{
            "code": "original",
            "label": "Original",
            "section": "audio",
            "is_original": True,
            "has_official_cc": False,
            "has_auto_cc": False,
            "use_auto_cc": False,
        }],
        "caption_langs": [],
        "auto_caption_langs": [],
    }


def probe_xiaohongshu(url: str) -> dict[str, Any]:
    from playwright.sync_api import sync_playwright

    note_info: dict[str, Any] = {}
    with sync_playwright() as p:
        context = launch_persistent_stealth_context(p)
        page = context.pages[0] if context.pages else context.new_page()
        try:
            page.goto(url, wait_until="domcontentloaded", timeout=25000)
            page.wait_for_timeout(2800)
            state = page.evaluate(
                """() => {
                    try {
                        const s = window.__INITIAL_STATE__;
                        const map = s && s.note && s.note.noteDetailMap ? s.note.noteDetailMap : null;
                        if (!map) return null;
                        const keys = Object.keys(map);
                        if (!keys.length) return null;
                        const note = (map[keys[0]] && map[keys[0]].note) || map[keys[0]];
                        if (!note) return null;
                        const v = note.video && note.video.media && note.video.media.stream;
                        let heights = [];
                        if (v) {
                            for (const k of ['h264', 'h265', 'av1']) {
                                if (Array.isArray(v[k])) {
                                    for (const item of v[k]) {
                                        const w = item.width || 0, h = item.height || 0;
                                        const tier = (w && h) ? Math.min(w, h) : (h || w);
                                        if (tier >= 240) heights.push(tier);
                                    }
                                }
                            }
                        }
                        const imgCount = Array.isArray(note.imageList) ? note.imageList.length : 0;
                        const tags = Array.isArray(note.tagList) ? note.tagList.map(t => (t && t.name) || '').filter(Boolean) : [];
                        return {
                            noteType: note.type || '',
                            title: note.title || '',
                            desc: note.desc || '',
                            author: (note.user && note.user.nickname) || '',
                            duration: (note.video && note.video.capa && note.video.capa.duration) || 0,
                            hasVideo: heights.length > 0 || note.type === 'video',
                            heights,
                            imgCount,
                            tags
                        };
                    } catch (e) { return null; }
                }"""
            )
            if isinstance(state, dict):
                note_info = state
        finally:
            context.close()

    if not note_info:
        raise RuntimeError("Could not inspect RedNote/XHS post (paste full share URL with ?xsec_token=…).")

    caption, hashtags = clean_caption_and_hashtags(note_info.get("desc") or "", note_info.get("tags") or [])
    title = (note_info.get("title") or "").strip() or (caption.splitlines()[0] if caption else "RedNote Post")
    author = note_info.get("author") or ""
    if note_info.get("hasVideo"):
        tiers = sorted({normalize_height_bucket(int(h)) for h in (note_info.get("heights") or []) if int(h) >= 240}, reverse=True)
        return {
            "ok": True,
            "probe": True,
            "platform": "rednote",
            "media_type": "video",
            "title": title,
            "author": author,
            "duration": int(note_info.get("duration") or 0),
            "image_count": 0,
            "hashtag_count": len(hashtags),
            "resolutions": [{"id": str(h), "label": resolution_label(h)} for h in tiers],
            "audio_langs": [{"code": "original", "label": "Original", "is_original": True, "has_official_cc": False}],
            "caption_langs": [],
        }

    return {
        "ok": True,
        "probe": True,
        "platform": "rednote",
        "media_type": "images",
        "title": title,
        "author": author,
        "duration": 0,
        "image_count": int(note_info.get("imgCount") or 1),
        "hashtag_count": len(hashtags),
        "resolutions": [],
        "audio_langs": [],
        "caption_langs": [],
    }


def _best_ig_image_url(node: dict[str, Any]) -> str:
    cands = ((node.get("image_versions2") or {}).get("candidates") or [])
    if isinstance(cands, list) and cands:
        # Candidates with explicit dimensions: pick largest area; otherwise candidates[0] is full-res original
        sized = [c for c in cands if isinstance(c, dict) and c.get("url") and (c.get("width") or c.get("height"))]
        if sized:
            best = max(sized, key=lambda c: int(c.get("width") or 0) * int(c.get("height") or 0))
            return str(best["url"])
        for c in cands:
            if isinstance(c, dict) and c.get("url"):
                return str(c["url"])
    return str(node.get("display_uri") or node.get("display_url") or "")


def _extract_instagram_media_info(url: str) -> dict[str, Any] | None:
    """Fetches public Instagram post/carousel/Reel JSON anonymously using yt-dlp's Instagram SJS/GraphQL extractor."""
    try:
        import yt_dlp
        from yt_dlp.extractor.instagram import InstagramIE, _id_to_pk
        from yt_dlp.utils import filter_dict, traverse_obj, urlencode_postdata
    except Exception:
        return None

    try:
        with yt_dlp.YoutubeDL({"quiet": True, "no_warnings": True, "proxy": ""}) as ydl:
            ie = InstagramIE(ydl)
            ie.initialize()
            m = ie._match_valid_url(url)
            if not m:
                return None
            sc = m.group("id")
            media_id = str(_id_to_pk(sc))
            product_info: dict[str, Any] | None = None

            # 1. Try GraphQL if curl-cffi impersonation is available
            if getattr(ie, "_can_impersonate", False):
                try:
                    api_check = ie._download_json(
                        f"{ie._API_BASE_URL}/web/get_ruling_for_content/", sc,
                        "Checking", errnote=False, fatal=False,
                        impersonate=True, headers=ie._api_headers,
                        query={"content_type": "MEDIA", "target_id": media_id},
                    ) or {}
                    csrf = ie._get_cookies("https://www.instagram.com").get("csrftoken")
                    csrf_val = csrf.value if (csrf and api_check.get("status") == "ok") else None
                    resp = ie._download_json(
                        "https://www.instagram.com/api/graphql", sc,
                        fatal=False, impersonate=True,
                        headers=filter_dict({
                            **ie._api_headers,
                            "X-FB-Friendly-Name": "PolarisLoggedOutDesktopWWWPostRootContentQuery",
                            "X-CSRFToken": csrf_val,
                            "X-FB-LSD": ie._lsd_token,
                            "X-Requested-With": "XMLHttpRequest",
                            "Referer": url,
                        }),
                        data=urlencode_postdata({
                            "lsd": ie._lsd_token,
                            "fb_api_caller_class": "RelayModern",
                            "fb_api_req_friendly_name": "PolarisLoggedOutDesktopWWWPostRootContentQuery",
                            "server_timestamps": "true",
                            "variables": json.dumps({"media_id": media_id}, separators=(",", ":")),
                            "doc_id": "27130156389949648",
                        }),
                    )
                    product_info = traverse_obj(resp, ("data", "xig_polaris_media", "if_not_gated_logged_out", {dict}))
                except Exception:
                    product_info = None

            # 2. Anonymous webpage SJS RelayPrefetchedStreamCache (fast, zero login!)
            if not product_info:
                webpage, _ = ie._download_webpage_handle(
                    f"https://www.instagram.com/p/{sc}", sc, impersonate=getattr(ie, "_can_impersonate", False)
                )
                media = traverse_obj(webpage, (
                    {ie._SJS_RE.findall}, ..., {json.loads},
                    "require", ..., ..., ..., "__bbox", "require",
                    lambda _, v: v[0] == "RelayPrefetchedStreamCache", ...,
                    lambda _, v: v["__bbox"]["result"]["data"]["xig_polaris_media"],
                    "__bbox", "result", "data", "xig_polaris_media", {dict}, any,
                ))
                product_info = traverse_obj(media, ("if_not_gated_logged_out", {dict}))

            if isinstance(product_info, dict) and product_info:
                product_info["_shortcode"] = sc
                return product_info
    except Exception:
        return None
    return None


def _parse_instagram_post(info: dict[str, Any]) -> dict[str, Any]:
    sc = str(info.get("_shortcode") or info.get("code") or "instagram_post")
    user = info.get("user") or {}
    username = (user.get("username") or "").strip()
    full_name = (user.get("full_name") or "").strip()
    author = f"@{username}" if username else full_name
    channel_url = f"https://www.instagram.com/{username}/" if username else ""
    raw_caption = ((info.get("caption") or {}).get("text") or "").strip()
    caption, hashtags = clean_caption_and_hashtags(raw_caption)
    first_line = next((ln.strip() for ln in caption.splitlines() if ln.strip()), "")
    display_title = (first_line[:72] if first_line else "") or (f"{author} ({sc})" if author else f"Instagram {sc}")
    published_at = format_timestamp(info.get("taken_at"))
    stats = {
        "likes": info.get("like_count"),
        "comments": info.get("comment_count"),
    }

    image_urls: list[str] = []
    video_urls: list[str] = []
    carousel = info.get("carousel_media") or []
    if isinstance(carousel, list) and carousel:
        for slide in carousel:
            if not isinstance(slide, dict):
                continue
            vids = slide.get("video_versions") or []
            if isinstance(vids, list) and vids and vids[0].get("url"):
                video_urls.append(str(vids[0]["url"]))
            else:
                iu = _best_ig_image_url(slide)
                if iu:
                    image_urls.append(iu)
    else:
        vids = info.get("video_versions") or []
        if isinstance(vids, list) and vids and vids[0].get("url"):
            video_urls.append(str(vids[0]["url"]))
        else:
            iu = _best_ig_image_url(info)
            if iu:
                image_urls.append(iu)

    return {
        "shortcode": sc,
        "title": display_title,
        "author": author,
        "channel_url": channel_url,
        "caption": caption,
        "hashtags": hashtags,
        "published_at": published_at,
        "stats": stats,
        "image_urls": image_urls,
        "video_urls": video_urls,
        "has_video": len(video_urls) > 0,
        "has_images": len(image_urls) > 0,
    }


def fetch_instagram(
    url: str,
    out_root: Path,
    mode: str,
    preferred_lang: str = "en",
    quality: str = "1080",
    allow_auto_cc: bool = False,
) -> dict[str, Any]:
    emit("STATUS", "Resolving Instagram post…")
    raw_info = _extract_instagram_media_info(url)
    if raw_info:
        parsed = _parse_instagram_post(raw_info)
        # Pure photo or photo carousel post (yt-dlp throws "There is no video in this post" on these!)
        if parsed["has_images"] and not parsed["has_video"]:
            emit("TITLE", parsed["title"])
            safe_title = sanitize_filename(parsed["title"], fallback=f"instagram_{parsed['shortcode']}")
            bundle_dir = bundle_dir_for(out_root, safe_title, fallback=f"instagram_{parsed['shortcode']}")
            headers = {"User-Agent": DEFAULT_UA, "Referer": "https://www.instagram.com/"}
            saved_names = download_images_into_bundle(parsed["image_urls"], bundle_dir, headers)
            md_path, _ = write_post_bundle_meta(
                bundle_dir,
                platform="instagram",
                url=url,
                title=parsed["title"],
                author=parsed["author"],
                channel_url=parsed["channel_url"],
                caption=parsed["caption"],
                hashtags=parsed["hashtags"],
                published_at=parsed["published_at"],
                stats=parsed["stats"],
                media_type="images",
                media_files=saved_names,
            )
            return {
                "ok": True,
                "platform": "instagram",
                "media_type": "images",
                "image_count": len(saved_names),
                "hashtag_count": len(parsed["hashtags"]),
                "title": parsed["title"],
                "author": parsed["author"],
                "duration": 0,
                "bundle_dir": str(bundle_dir),
                "file_path": str(bundle_dir),
                "post_md_path": str(md_path),
            }
    # Video / Reel / mixed carousel -> standard yt-dlp pipeline
    return fetch_ytdlp(url, "instagram", out_root, mode, preferred_lang, quality, allow_auto_cc=allow_auto_cc)


def probe_instagram(url: str, preferred_lang: str = "en") -> dict[str, Any]:
    raw_info = _extract_instagram_media_info(url)
    if raw_info:
        parsed = _parse_instagram_post(raw_info)
        if parsed["has_images"] and not parsed["has_video"]:
            return {
                "ok": True,
                "probe": True,
                "platform": "instagram",
                "media_type": "images",
                "title": parsed["title"],
                "author": parsed["author"],
                "duration": 0,
                "max_fps": 0,
                "is_hdr": False,
                "chapter_count": 0,
                "image_count": len(parsed["image_urls"]),
                "hashtag_count": len(parsed["hashtags"]),
                "resolutions": [],
                "audio_langs": [],
                "caption_langs": [],
                "auto_caption_langs": [],
            }
    return probe_ytdlp(url, "instagram", preferred_lang)


def main() -> None:
    parser = argparse.ArgumentParser(description="Universal multi-platform media, caption & subtitle bundler for Siphon")
    parser.add_argument("input", help="URL or raw share text containing a URL")
    parser.add_argument("--out", type=Path, default=None, help="Unified Siphon output root folder (required unless --probe)")
    parser.add_argument("--probe", action="store_true", help="Inspect link metadata, real resolutions, audio tracks & official captions without downloading")
    parser.add_argument("--mode", choices=["video", "audio"], default="video", help="Download full media or fast audio/captions")
    parser.add_argument("--lang", default="en", help="Preferred audio/caption language code (e.g. en, zh, ar, fr, original)")
    parser.add_argument("--quality", default="1080", help="Max video resolution height (best, 2160, 1440, 1080, 720, 480, 360, audio)")
    parser.add_argument("--allow-auto-cc", action="store_true", help="Allow instant download of AI auto-generated captions instead of local/cloud ASR")
    args = parser.parse_args()

    url = extract_url(args.input)
    if not url:
        emit("RESULT", {"ok": False, "error": "No valid URL found in pasted text."})
        sys.exit(1)

    platform = detect_platform(url)
    try:
        if args.probe:
            if platform == "image":
                parsed = urllib.parse.urlparse(url)
                res = {
                    "ok": True, "probe": True, "platform": "image", "media_type": "images",
                    "title": Path(parsed.path).stem or "Image", "author": parsed.netloc,
                    "duration": 0, "image_count": 1, "hashtag_count": 0,
                    "resolutions": [], "audio_langs": [], "caption_langs": [], "auto_caption_langs": [],
                }
            elif platform == "douyin":
                res = probe_douyin(url)
            elif platform == "xiaohongshu":
                res = probe_xiaohongshu(url)
            elif platform == "instagram":
                res = probe_instagram(url, args.lang)
            else:
                res = probe_ytdlp(url, platform, args.lang)
            emit("RESULT", res)
            return

        if args.out is None:
            raise RuntimeError("--out is required when downloading.")

        if platform == "image":
            res = fetch_direct_image(url, args.out)
        elif platform == "douyin":
            res = fetch_douyin(url, args.out, args.mode, args.quality)
        elif platform == "instagram":
            res = fetch_instagram(url, args.out, args.mode, args.lang, args.quality, allow_auto_cc=args.allow_auto_cc)
        elif platform == "xiaohongshu":
            if "rednote.com" in url.lower():
                res = fetch_xiaohongshu_playwright(url, args.out, args.mode)
            else:
                try:
                    res = fetch_ytdlp(url, platform, args.out, args.mode, args.lang, args.quality, allow_auto_cc=args.allow_auto_cc)
                except Exception:
                    res = fetch_xiaohongshu_playwright(url, args.out, args.mode)
        else:
            res = fetch_ytdlp(url, platform, args.out, args.mode, args.lang, args.quality, allow_auto_cc=args.allow_auto_cc)
        emit("RESULT", res)
    except Exception as exc:
        emit("RESULT", {"ok": False, "platform": platform, "error": str(exc)})
        sys.exit(1)


if __name__ == "__main__":
    main()
