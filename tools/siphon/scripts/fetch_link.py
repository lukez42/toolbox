#!/usr/bin/env python3
"""
Universal multi-platform video, audio, image/carousel & official-caption fetcher for Siphon.
Supports raw share text or URLs from:
  - Douyin (v.douyin.com / douyin.com) — watermark-free MP4 & photo carousels
  - RedNote / Xiaohongshu (rednote.com / xiaohongshu.com / xhslink.com) — MP4 & photo carousels
  - Bilibili (b23.tv / bilibili.com, including /en/video/) — full H.264+AAC MP4 or audio
  - YouTube & 1000+ other sites — official manual captions fast-path, preferred-language audio/MP4
  - Direct image URLs (.jpg/.png/.webp/.gif)

Streams status lines to stdout for live GUI progress:
  STATUS:<message>
  PROGRESS:<0-100>
  RESULT:<json>
"""

from __future__ import annotations

import argparse
import glob
import html as html_lib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any


URL_RE = re.compile(r"(?:https?://|www\.)[^\s<>\"'\]）】》]+")
YOUTUBE_ID_RE = re.compile(r"(?:youtu\.be/|youtube\.com/(?:watch\?.*?v=|shorts/|embed/|live/))([A-Za-z0-9_-]{11})")
BILI_LANG_RE = re.compile(r"(https?://(?:www\.|m\.)?bilibili\.com)/[a-z]{2}(?:-[A-Za-z]+)?(/video/)")
DIRECT_IMAGE_EXT_RE = re.compile(r"\.(jpe?g|png|webp|gif|heic|bmp)(?:[?#].*)?$", re.I)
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
    # Normalize Bilibili localized URLs (e.g. bilibili.com/en/video/BV... -> bilibili.com/video/BV...)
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


def unique_path(out_dir: Path, stem: str, ext: str) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    base = out_dir / f"{stem}.{ext}"
    if not base.exists():
        return base
    for i in range(2, 100):
        cand = out_dir / f"{stem}_{i}.{ext}"
        if not cand.exists():
            return cand
    return out_dir / f"{stem}_{os.getpid()}.{ext}"


def unique_dir(parent: Path, name: str) -> Path:
    parent.mkdir(parents=True, exist_ok=True)
    base = parent / name
    if not base.exists():
        base.mkdir(parents=True, exist_ok=True)
        return base
    for i in range(2, 100):
        cand = parent / f"{name}_{i}"
        if not cand.exists():
            cand.mkdir(parents=True, exist_ok=True)
            return cand
    cand = parent / f"{name}_{os.getpid()}"
    cand.mkdir(parents=True, exist_ok=True)
    return cand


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
    """Converts WebP images to universally compatible high-quality JPG via ffmpeg when available."""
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


def download_image_carousel(
    image_urls: list[str],
    images_dir: Path,
    title: str,
    headers: dict[str, str],
) -> tuple[Path, int]:
    """Downloads 1 or more images into Images/<Title>.jpg (single) or Images/<Title>/01.jpg... (album)."""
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

    if total == 1:
        data, ctype = http_get_bytes(clean_urls[0], headers=headers, timeout=30)
        ext = detect_image_ext(data, ctype, clean_urls[0])
        dest = unique_path(images_dir, title, ext)
        dest.write_bytes(data)
        if ext == "webp":
            dest = convert_webp_to_jpg_if_possible(dest)
        emit("PROGRESS", 100)
        return dest, 1

    album_dir = unique_dir(images_dir, title)
    saved = 0
    for idx, img_url in enumerate(clean_urls, start=1):
        try:
            data, ctype = http_get_bytes(img_url, headers=headers, timeout=30)
            if len(data) < 256:
                continue
            ext = detect_image_ext(data, ctype, img_url)
            dest = album_dir / f"{idx:02d}.{ext}"
            dest.write_bytes(data)
            if ext == "webp":
                convert_webp_to_jpg_if_possible(dest)
            saved += 1
        except Exception:
            continue
        pct = min(99, max(5, int(idx * 100 / total)))
        emit("PROGRESS", pct)

    if saved == 0:
        shutil.rmtree(album_dir, ignore_errors=True)
        raise RuntimeError("Failed to download images from carousel.")
    emit("PROGRESS", 100)
    return album_dir, saved


def save_caption_transcript(transcripts_dir: Path, title: str, caption: str) -> Path | None:
    text = (caption or "").strip()
    if not text:
        return None
    dest = unique_path(transcripts_dir, title, "txt")
    dest.write_text(text + "\n", encoding="utf-8")
    return dest


def download_stream(url: str, dest: Path, headers: dict[str, str]) -> Path:
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    req = urllib.request.Request(url, headers=headers)
    with opener.open(req, timeout=60) as resp:
        total = int(resp.headers.get("Content-Length") or 0)
        done = 0
        last_pct = -1
        tmp = dest.with_suffix(dest.suffix + ".part")
        with open(tmp, "wb") as f:
            while True:
                chunk = resp.read(256 * 1024)
                if not chunk:
                    break
                f.write(chunk)
                done += len(chunk)
                if total > 0:
                    pct = min(99, max(1, int(done * 100 / total)))
                    if pct != last_pct:
                        emit("PROGRESS", pct)
                        last_pct = pct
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


# MARK: - Official Subtitles Fast-Path (YouTube & yt-dlp sites)

def match_official_sub_lang(subtitles: dict[str, Any], preferred_lang: str, video_lang: str = "") -> str | None:
    """Matches preferred language against OFFICIAL manual `subtitles` ONLY (never automatic_captions)."""
    if not isinstance(subtitles, dict) or not subtitles:
        return None
    keys = list(subtitles.keys())
    low_map = {k.lower(): k for k in keys}

    pref = preferred_lang.strip().lower()
    if pref == "en":
        candidates = ["en", "en-us", "en-gb", "en-orig", "en-ca", "en-au"]
        for c in candidates:
            if c in low_map:
                return low_map[c]
        for k in keys:
            if k.lower().startswith("en-") or k.lower().startswith("en_"):
                return k
        return None

    if pref == "zh":
        candidates = ["zh-hans", "zh-cn", "zh", "zh-sg", "zh-hant", "zh-tw", "zh-hk"]
        for c in candidates:
            if c in low_map:
                return low_map[c]
        for k in keys:
            if k.lower().startswith("zh"):
                return k
        return None

    # Original mode: match video's native language if present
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
    """Parses VTT into [(start_srt, end_srt, clean_text)] with duplicate-line collapsing."""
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
    transcripts_dir: Path,
    preferred_lang: str,
) -> dict[str, Any] | None:
    """Fast-path: if official (creator-uploaded) captions exist for preferred_lang, download directly."""
    ytdlp = find_bin("yt-dlp")
    emit("STATUS", "Checking official captions…")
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
        cmd += ["--extractor-args", f"youtube:lang={lang_code}"]
    cmd.append(url)

    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if r.returncode != 0 or not r.stdout.strip():
            return None
        info = json.loads(r.stdout.strip().splitlines()[-1])
    except Exception:
        return None

    subtitles = info.get("subtitles") or {}
    video_lang = info.get("language") or ""
    matched_key = match_official_sub_lang(subtitles, preferred_lang, video_lang)
    if not matched_key:
        return None

    tracks = subtitles.get(matched_key) or []
    if not isinstance(tracks, list) or not tracks:
        return None

    # Try VTT first, fallback SRT (with 1 retry on transient YouTube timedtext hiccups)
    candidates: list[dict[str, Any]] = []
    for ext_pref in ("vtt", "srt"):
        for t in tracks:
            if isinstance(t, dict) and t.get("ext") == ext_pref and t.get("url"):
                candidates.append(t)
                break
    if not candidates:
        return None

    emit("STATUS", f"Downloading official {matched_key} captions…")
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

    raw_title = localized_title or info.get("title") or "transcript"
    stem = sanitize_filename(raw_title, fallback="transcript")
    author = info.get("uploader") or info.get("channel") or ""
    duration_sec = int(float(info.get("duration") or 0))

    transcripts_dir.mkdir(parents=True, exist_ok=True)
    txt_path = unique_path(transcripts_dir, stem, "txt")
    base_stem = txt_path.stem
    srt_path = transcripts_dir / f"{base_stem}.srt"
    vtt_path = transcripts_dir / f"{base_stem}.vtt"

    # Build clean full text (deduplicated)
    plain_lines: list[str] = []
    for _, _, text in cues:
        if not plain_lines or plain_lines[-1] != text:
            plain_lines.append(text)
    full_text = "\n".join(plain_lines).strip() + "\n"
    txt_path.write_text(full_text, encoding="utf-8")

    # Build SRT
    srt_blocks = [
        f"{idx}\n{st} --> {en}\n{txt}\n"
        for idx, (st, en, txt) in enumerate(cues, start=1)
    ]
    srt_path.write_text("\n".join(srt_blocks), encoding="utf-8")

    # Save VTT
    if raw_text.lstrip().startswith("WEBVTT"):
        vtt_path.write_text(raw_text, encoding="utf-8")
    else:
        vtt_blocks = ["WEBVTT\n"] + [
            f"{st.replace(',', '.')} --> {en.replace(',', '.')}\n{txt}\n"
            for st, en, txt in cues
        ]
        vtt_path.write_text("\n".join(vtt_blocks), encoding="utf-8")

    emit("PROGRESS", 100)
    return {
        "ok": True,
        "platform": platform,
        "media_type": "captions",
        "used_official_subs": True,
        "sub_lang": matched_key,
        "title": raw_title,
        "author": author,
        "duration": duration_sec,
        "file_path": str(txt_path),
        "transcript_path": str(txt_path),
    }


# MARK: - Platform Fetchers

def fetch_direct_image(url: str, images_dir: Path) -> dict[str, Any]:
    parsed = urllib.parse.urlparse(url)
    stem = sanitize_filename(Path(parsed.path).stem, fallback="image")
    dest, count = download_image_carousel([url], images_dir, stem, {"User-Agent": DEFAULT_UA})
    return {
        "ok": True,
        "platform": "image",
        "media_type": "images",
        "image_count": count,
        "title": stem,
        "author": parsed.netloc,
        "duration": 0,
        "file_path": str(dest),
    }


def fetch_douyin(url: str, out_dir: Path, images_dir: Path, transcripts_dir: Path, mode: str) -> dict[str, Any]:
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
    title = sanitize_filename(raw_desc, fallback="douyin_media")
    author = (detail_data.get("author") or {}).get("nickname") or ""
    headers = {"User-Agent": DEFAULT_UA, "Referer": "https://www.douyin.com/"}

    # Check if this Douyin post is a photo carousel (aweme_type == 68 or non-empty images[])
    images_arr = detail_data.get("images") or []
    if isinstance(images_arr, list) and len(images_arr) > 0:
        img_urls: list[str] = []
        for item in images_arr:
            if not isinstance(item, dict):
                continue
            ulist = item.get("url_list") or []
            # Prefer non-webp / jpeg URL if listed
            chosen = next((u for u in ulist if ".jpeg" in u.lower() or ".jpg" in u.lower() or ".png" in u.lower()), None)
            if not chosen and ulist:
                chosen = ulist[0]
            if chosen:
                img_urls.append(chosen)
        if img_urls:
            saved_path, count = download_image_carousel(img_urls, images_dir, title, headers)
            res: dict[str, Any] = {
                "ok": True,
                "platform": "douyin",
                "media_type": "images",
                "image_count": count,
                "title": title,
                "author": author,
                "duration": 0,
                "file_path": str(saved_path),
            }
            if mode == "audio" and raw_desc:
                tpath = save_caption_transcript(transcripts_dir, title, raw_desc)
                if tpath:
                    res["transcript_path"] = str(tpath)
            return res

    video = detail_data.get("video") or {}
    dur_ms = video.get("duration") or 0
    duration_sec = int(dur_ms / 1000) if dur_ms > 1000 else int(dur_ms)

    video_urls: list[str] = []
    bit_rates = video.get("bit_rate") or []
    if isinstance(bit_rates, list) and bit_rates:
        sorted_br = sorted(bit_rates, key=lambda b: b.get("bit_rate", 0), reverse=True)
        for br in sorted_br:
            for u in ((br.get("play_addr") or {}).get("url_list") or []):
                video_urls.append(u.replace("playwm", "play"))
    for u in ((video.get("play_addr") or {}).get("url_list") or []):
        video_urls.append(u.replace("playwm", "play"))
    video_urls.extend(media_candidates)

    if not video_urls:
        raise RuntimeError("No downloadable Douyin video or images found.")

    emit("STATUS", f"Downloading {title[:32]}…")
    dest = unique_path(out_dir, title, "mp4")
    last_err: Exception | None = None
    for cand_url in video_urls[:5]:
        try:
            download_stream(cand_url, dest, headers)
            last_err = None
            break
        except Exception as exc:
            last_err = exc
    if last_err is not None:
        raise RuntimeError(f"Douyin download failed: {last_err}")

    return {
        "ok": True,
        "platform": "douyin",
        "media_type": "video",
        "title": title,
        "author": author,
        "duration": duration_sec,
        "file_path": str(dest),
    }


def fetch_xiaohongshu_playwright(
    url: str,
    out_dir: Path,
    images_dir: Path,
    transcripts_dir: Path,
    mode: str,
) -> dict[str, Any]:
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
                        }
                        // Fallback DOM scan for carousel slides if __INITIAL_STATE__ was empty
                        if (!imageUrls.length) {
                            const domImgs = Array.from(document.querySelectorAll('.swiper-slide:not(.swiper-slide-duplicate) img, .note-slider-img img, img'))
                                .map(i => i.src || i.getAttribute('data-src') || '')
                                .filter(u => (u.includes('sns-web') || u.includes('sns-webpic') || u.includes('notes_pre_post')) && !u.includes('avatar'));
                            imageUrls = Array.from(new Set(domImgs));
                        }
                        return {
                            noteType: (note && note.type) || '',
                            title: (note && (note.title || note.desc)) || '',
                            desc: (note && note.desc) || '',
                            author: (note && note.user && note.user.nickname) || '',
                            duration: (note && note.video && note.video.capa && note.video.capa.duration) || 0,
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
    author = note_info.get("author") or ""
    duration_sec = int(note_info.get("duration") or 0)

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
        title = sanitize_filename(raw_title, fallback="rednote_video")
        emit("STATUS", f"Downloading {title[:32]}…")
        dest = unique_path(out_dir, title, "mp4")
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
        return {
            "ok": True,
            "platform": "rednote",
            "media_type": "video",
            "title": title,
            "author": author,
            "duration": duration_sec,
            "file_path": str(dest),
        }

    # 2. Image / Carousel note
    image_urls = list(note_info.get("imageUrls") or [])
    if image_urls:
        title = sanitize_filename(raw_title or raw_desc, fallback="rednote_photos")
        saved_path, count = download_image_carousel(image_urls, images_dir, title, headers)
        res: dict[str, Any] = {
            "ok": True,
            "platform": "rednote",
            "media_type": "images",
            "image_count": count,
            "title": title,
            "author": author,
            "duration": 0,
            "file_path": str(saved_path),
        }
        if raw_title and raw_desc and not raw_desc.startswith(raw_title):
            full_caption = f"{raw_title}\n\n{raw_desc}".strip()
        else:
            full_caption = (raw_desc or raw_title).strip()
        if mode == "audio" and full_caption:
            tpath = save_caption_transcript(transcripts_dir, title, full_caption)
            if tpath:
                res["transcript_path"] = str(tpath)
        return res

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
    out_dir: Path,
    transcripts_dir: Path,
    mode: str,
    preferred_lang: str = "en",
) -> dict[str, Any]:
    # Fast-path: When transcribing YouTube (or other yt-dlp sites with anonymous official captions),
    # grab creator-uploaded official subtitles directly instead of downloading audio & running ASR.
    if mode == "audio" and platform == "youtube":
        sub_res = try_fetch_official_captions(url, platform, transcripts_dir, preferred_lang)
        if sub_res is not None:
            return sub_res
        emit("STATUS", "No official captions · downloading audio…")

    ytdlp = find_bin("yt-dlp")
    ffmpeg = find_bin("ffmpeg")
    out_dir.mkdir(parents=True, exist_ok=True)
    emit("STATUS", f"Fetching from {platform.capitalize()}…")

    before_files = {p.name for p in out_dir.iterdir() if p.is_file()}

    out_tmpl = str(out_dir / "%(title).80B.%(ext)s")
    cmd = [
        ytdlp,
        "--proxy", "",
        "--no-playlist",
        "--progress",
        "--newline",
        "--windows-filenames",
        "--socket-timeout", "20",
        "--retries", "10",
        "--fragment-retries", "10",
        "--extractor-retries", "3",
        "--concurrent-fragments", "4",
        "--ffmpeg-location", os.path.dirname(ffmpeg),
        "-o", out_tmpl,
        "--print", "after_move:FINAL_PATH:%(filepath)s",
        "--print", "before_dl:META_TITLE:%(title)s",
        "--print", "before_dl:META_AUTHOR:%(uploader)s",
        "--print", "before_dl:META_DURATION:%(duration)s",
    ]

    lang_code = preferred_lang.strip().lower()
    use_lang_filter = lang_code in ("en", "zh")
    localized_title: str | None = None
    if platform == "youtube" and use_lang_filter:
        localized_title = fetch_youtube_localized_title(url, lang_code)
        cmd += ["--extractor-args", f"youtube:lang={lang_code}"]
    elif platform == "bilibili":
        # Chunked range requests prevent Akamai CDN mid-stream throttling/drops on large Bilibili files
        cmd += ["--http-chunk-size", "10M"]

    if localized_title:
        safe_stem = sanitize_filename(localized_title, fallback="video")
        out_tmpl = str(out_dir / f"{safe_stem}.%(ext)s")
        o_idx = cmd.index("-o")
        cmd[o_idx + 1] = out_tmpl

    if mode == "audio":
        if use_lang_filter:
            fmt = f"ba[language^={lang_code}][ext=m4a]/ba[language^={lang_code}]/bestaudio[ext=m4a]/bestaudio/best"
        else:
            fmt = "bestaudio[ext=m4a]/bestaudio/best"
        cmd += ["-f", fmt, "-x", "--audio-format", "m4a"]
    else:
        if use_lang_filter:
            fmt = (
                f"bv*[height<=1080][vcodec^=avc1][ext=mp4]+ba[language^={lang_code}][ext=m4a]/"
                f"bv*[height<=1080][vcodec^=avc1][ext=mp4]+ba[language^={lang_code}]/"
                f"bv*[height<=1080][ext=mp4]+ba[language^={lang_code}][ext=m4a]/"
                f"bv*[height<=1080][ext=mp4]+ba[language^={lang_code}]/"
                "bv*[height<=1080][vcodec^=avc1][ext=mp4]+ba[ext=m4a]/"
                "bv*[height<=1080][ext=mp4]+ba[ext=m4a]/"
                "bv*[height<=1080]+ba/"
                "b[height<=1080][ext=mp4]/b"
            )
        else:
            fmt = (
                "bv*[height<=1080][vcodec^=avc1][ext=mp4]+ba[ext=m4a]/"
                "bv*[height<=1080][ext=mp4]+ba[ext=m4a]/"
                "bv*[height<=1080]+ba/"
                "b[height<=1080][ext=mp4]/b"
            )
        cmd += ["-f", fmt, "--merge-output-format", "mp4"]
    cmd.append(url)

    pct_re = re.compile(r"\[download\]\s+(\d+(?:\.\d+)?)%")
    final_path = ""
    title = ""
    author = ""
    duration_sec = 0
    err_lines: list[str] = []
    warn_lines: list[str] = []
    stream_idx = 0
    is_two_stream = (mode == "video")
    last_emitted_pct = -1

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
            final_path = s[len("FINAL_PATH:"):].strip()
        elif s.startswith("META_TITLE:"):
            title = s[len("META_TITLE:"):].strip()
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
            m = pct_re.search(s)
            if m:
                raw_pct = float(m.group(1))
                if is_two_stream:
                    # Smooth monotonic progress across Video (5-78%) + Audio (78-95%) + Merge (96-100%)
                    if stream_idx <= 1:
                        mapped = int(5 + raw_pct * 0.73)
                    else:
                        mapped = int(78 + raw_pct * 0.17)
                else:
                    mapped = int(5 + raw_pct * 0.90)
                mapped = min(95, max(5, mapped))
                if mapped > last_emitted_pct:
                    emit("PROGRESS", mapped)
                    last_emitted_pct = mapped
            elif "ERROR:" in s:
                detail = s.split("ERROR:", 1)[1].strip()
                if detail:
                    err_lines.append(detail)
                else:
                    err_lines.append("Connection timed out or dropped by server — please retry.")
            elif "WARNING:" in s:
                warn_lines.append(s)

    rc = proc.wait()
    if rc != 0 or not final_path or not os.path.exists(final_path):
        # Clean up any partial .part or orphaned unmerged DASH temp files (*.f12345.mp4 / *.f12345.m4a)
        for p in out_dir.iterdir():
            if not p.is_file() or p.name in before_files:
                continue
            if p.name.endswith(".part") or re.search(r"\.f\d+\.[a-z0-9]{2,4}$", p.name, re.I):
                try:
                    p.unlink()
                except Exception:
                    pass
        msg = err_lines[-1] if err_lines else (warn_lines[-1] if warn_lines else f"yt-dlp exited with code {rc}")
        raise RuntimeError(msg)

    # Verify video downloads actually include an audio track (never silently deliver a mute DASH stream)
    if mode == "video" and not has_audio_stream(final_path):
        emit("STATUS", "Warning: source video has no audio stream")

    emit("PROGRESS", 100)
    return {
        "ok": True,
        "platform": platform,
        "media_type": "audio" if mode == "audio" else "video",
        "title": localized_title or title or Path(final_path).stem,
        "author": "" if author == "NA" else author,
        "duration": duration_sec,
        "file_path": final_path,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Universal multi-platform media & caption fetcher for Siphon")
    parser.add_argument("input", help="URL or raw share text containing a URL")
    parser.add_argument("--out", type=Path, required=True, help="Destination folder for downloaded videos/audio")
    parser.add_argument("--images-dir", type=Path, default=None, help="Destination folder for downloaded images/carousels")
    parser.add_argument("--transcripts-dir", type=Path, default=None, help="Destination folder for official captions/text")
    parser.add_argument("--mode", choices=["video", "audio"], default="video", help="Download full media or fast audio/captions")
    parser.add_argument("--lang", choices=["en", "zh", "original"], default="en", help="Preferred audio/caption language")
    args = parser.parse_args()

    images_dir = args.images_dir or (args.out.parent / "Images")
    transcripts_dir = args.transcripts_dir or (args.out.parent / "Transcripts")

    url = extract_url(args.input)
    if not url:
        emit("RESULT", {"ok": False, "error": "No valid URL found in pasted text."})
        sys.exit(1)

    platform = detect_platform(url)
    try:
        if platform == "image":
            res = fetch_direct_image(url, images_dir)
        elif platform == "douyin":
            res = fetch_douyin(url, args.out, images_dir, transcripts_dir, args.mode)
        elif platform == "xiaohongshu":
            if "rednote.com" in url.lower():
                res = fetch_xiaohongshu_playwright(url, args.out, images_dir, transcripts_dir, args.mode)
            else:
                try:
                    res = fetch_ytdlp(url, platform, args.out, transcripts_dir, args.mode, args.lang)
                except Exception:
                    res = fetch_xiaohongshu_playwright(url, args.out, images_dir, transcripts_dir, args.mode)
        else:
            res = fetch_ytdlp(url, platform, args.out, transcripts_dir, args.mode, args.lang)
        emit("RESULT", res)
    except Exception as exc:
        emit("RESULT", {"ok": False, "platform": platform, "error": str(exc)})
        sys.exit(1)


if __name__ == "__main__":
    main()
