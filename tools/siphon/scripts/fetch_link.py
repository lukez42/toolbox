#!/usr/bin/env python3
"""
Universal multi-platform video/audio fetcher for Siphon.
Supports raw share text or URLs from:
  - Douyin (v.douyin.com / douyin.com) — anonymous logged-out Chromium, watermark-free MP4
  - Xiaohongshu (xhslink.com / xiaohongshu.com) — yt-dlp with anonymous Chromium fallback
  - Bilibili (b23.tv / bilibili.com) — yt-dlp
  - YouTube & 1000+ other sites — yt-dlp

Streams status lines to stdout for live GUI progress:
  STATUS:<message>
  PROGRESS:<0-100>
  RESULT:<json>
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path
from typing import Any


URL_RE = re.compile(r"(?:https?://|www\.)[^\s<>\"'\]）】》]+")
YOUTUBE_ID_RE = re.compile(r"(?:youtu\.be/|youtube\.com/(?:watch\?.*?v=|shorts/|embed/|live/))([A-Za-z0-9_-]{11})")
BILI_LANG_RE = re.compile(r"(https?://(?:www\.|m\.)?bilibili\.com)/[a-z]{2}(?:-[A-Za-z]+)?(/video/)")
CHROME_CANDIDATES = [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
]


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
    return "web"


def fetch_youtube_localized_title(url: str, lang_code: str) -> str | None:
    """Fetches YouTube's auto-translated/localized title (e.g. English) from videoPrimaryInfoRenderer."""
    m = YOUTUBE_ID_RE.search(url)
    if not m or lang_code not in ("en", "zh"):
        return None
    vid = m.group(1)
    hl = "en" if lang_code == "en" else "zh-CN"
    accept_lang = "en-US,en;q=0.9" if lang_code == "en" else "zh-CN,zh;q=0.9"
    try:
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        req = urllib.request.Request(
            f"https://www.youtube.com/watch?v={vid}&hl={hl}",
            headers={
                "Accept-Language": accept_lang,
                "User-Agent": (
                    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
                    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
                ),
            },
        )
        html = opener.open(req, timeout=10).read().decode("utf-8", errors="replace")
        tm = re.search(r'"videoPrimaryInfoRenderer":\{"title":\{"runs":\[\{"text":"((?:\\.|[^"\\])+)"', html)
        if tm:
            decoded = json.loads(f'"{tm.group(1)}"')
            if decoded and decoded.strip():
                return decoded.strip()
    except Exception:
        pass
    return None


def sanitize_filename(name: str, fallback: str = "video") -> str:
    cleaned = re.sub(r'[\\/:*?"<>|\r\n\t]+', " ", name or "").strip()
    cleaned = re.sub(r"\s+", " ", cleaned)
    cleaned = cleaned[:80].strip(" .")
    return cleaned or fallback


def find_bin(name: str) -> str:
    # Prefer Siphon's own virtualenv bin first (ensures latest yt-dlp, not stale Homebrew copy)
    venv_bin = os.path.join(os.path.dirname(sys.executable), name)
    if os.path.isfile(venv_bin) and os.access(venv_bin, os.X_OK):
        return venv_bin
    for d in ("/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return shutil.which(name) or name


def find_chromium_executable() -> str | None:
    # 1. Prefer Playwright's cached Chromium if available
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
    # 2. Fall back to installed Chromium/Chrome browser
    for c in CHROME_CANDIDATES:
        if os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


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


def fetch_douyin(url: str, out_dir: Path, mode: str) -> dict[str, Any]:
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
            # First-ever visit mints anonymous ttwid cookie; one reload yields HTTP 200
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
        raise RuntimeError("Could not resolve Douyin video (link may be expired, private, or photo-only).")

    title = sanitize_filename(detail_data.get("desc") or "", fallback="douyin_video")
    author = (detail_data.get("author") or {}).get("nickname") or ""
    video = detail_data.get("video") or {}
    dur_ms = video.get("duration") or 0
    duration_sec = int(dur_ms / 1000) if dur_ms > 1000 else int(dur_ms)

    # Pick highest-quality watermark-free URL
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
        raise RuntimeError("No downloadable Douyin video stream found.")

    headers = {
        "User-Agent": (
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
            "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        ),
        "Referer": "https://www.douyin.com/",
    }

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
        "title": title,
        "author": author,
        "duration": duration_sec,
        "file_path": str(dest),
    }


def fetch_xiaohongshu_playwright(url: str, out_dir: Path) -> dict[str, Any]:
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
            page.wait_for_timeout(3000)
            state = page.evaluate(
                """() => {
                    try {
                        const s = window.__INITIAL_STATE__;
                        if (!s || !s.note || !s.note.noteDetailMap) return null;
                        const map = s.note.noteDetailMap;
                        const firstKey = Object.keys(map)[0];
                        const note = map[firstKey] && map[firstKey].note;
                        if (!note) return null;
                        const v = note.video && note.video.media && note.video.media.stream;
                        let urls = [];
                        if (v) {
                            for (const k of ['h264', 'h265', 'av1']) {
                                if (Array.isArray(v[k])) {
                                    for (const item of v[k]) {
                                        if (item.masterUrl) urls.push(item.masterUrl);
                                        if (Array.isArray(item.backupUrls)) urls.push(...item.backupUrls);
                                    }
                                }
                            }
                        }
                        return {
                            title: note.title || note.desc || '',
                            author: (note.user && note.user.nickname) || '',
                            duration: (note.video && note.video.capa && note.video.capa.duration) || 0,
                            urls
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

    urls = list(note_info.get("urls") or []) + network_mp4s
    # Upgrade http:// rednotecdn/xhscdn URLs to https:// first
    dedup_urls: list[str] = []
    for u in urls:
        if not u:
            continue
        https_u = "https://" + u[len("http://"):] if u.startswith("http://") else u
        if https_u not in dedup_urls:
            dedup_urls.append(https_u)
        if u != https_u and u not in dedup_urls:
            dedup_urls.append(u)

    if not dedup_urls:
        raise RuntimeError("No downloadable RedNote/XHS video found (may be an image post or login-gated).")

    title = sanitize_filename(note_info.get("title") or "", fallback="rednote_video")
    author = note_info.get("author") or ""
    duration_sec = int(note_info.get("duration") or 0)

    emit("STATUS", f"Downloading {title[:32]}…")
    dest = unique_path(out_dir, title, "mp4")
    referer = "https://www.rednote.com/" if "rednote.com" in url.lower() else "https://www.xiaohongshu.com/"
    headers = {
        "User-Agent": (
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
            "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        ),
        "Referer": referer,
    }
    last_err: Exception | None = None
    for cand in dedup_urls[:6]:
        try:
            download_stream(cand, dest, headers)
            last_err = None
            break
        except Exception as exc:
            last_err = exc
    if last_err is not None:
        raise RuntimeError(f"RedNote/XHS download failed: {last_err}")

    return {
        "ok": True,
        "platform": "rednote",
        "title": title,
        "author": author,
        "duration": duration_sec,
        "file_path": str(dest),
    }


def fetch_ytdlp(url: str, platform: str, out_dir: Path, mode: str, preferred_lang: str = "en") -> dict[str, Any]:
    ytdlp = find_bin("yt-dlp")
    ffmpeg = find_bin("ffmpeg")
    out_dir.mkdir(parents=True, exist_ok=True)
    emit("STATUS", f"Fetching from {platform.capitalize()}…")

    out_tmpl = str(out_dir / "%(title).80B.%(ext)s")
    cmd = [
        ytdlp,
        "--proxy", "",
        "--no-playlist",
        "--newline",
        "--windows-filenames",
        "--retries", "3",
        "--fragment-retries", "3",
        "--extractor-retries", "3",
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

    if localized_title:
        safe_stem = sanitize_filename(localized_title, fallback="video")
        out_tmpl = str(out_dir / f"{safe_stem}.%(ext)s")
        # Update -o argument to use the localized English/Chinese title directly!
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
                "b[height<=1080][ext=mp4]/bv*[height<=1080]+ba/b"
            )
        else:
            fmt = (
                "bv*[height<=1080][vcodec^=avc1][ext=mp4]+ba[ext=m4a]/"
                "bv*[height<=1080][ext=mp4]+ba[ext=m4a]/"
                "b[height<=1080][ext=mp4]/bv*[height<=1080]+ba/b"
            )
        cmd += ["-f", fmt, "--merge-output-format", "mp4"]
    cmd.append(url)

    pct_re = re.compile(r"\[download\]\s+(\d+(?:\.\d+)?)%")
    final_path = ""
    title = ""
    author = ""
    duration_sec = 0
    err_lines: list[str] = []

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
        else:
            m = pct_re.search(s)
            if m:
                emit("PROGRESS", min(99, max(1, int(float(m.group(1))))))
            elif "ERROR:" in s:
                err_lines.append(s)

    rc = proc.wait()
    if rc != 0 or not final_path or not os.path.exists(final_path):
        # Clean up any partial .part downloads left behind on failure
        for part in out_dir.glob("*.part"):
            try:
                part.unlink()
            except Exception:
                pass
        msg = err_lines[-1] if err_lines else f"yt-dlp exited with code {rc}"
        raise RuntimeError(msg)

    emit("PROGRESS", 100)
    return {
        "ok": True,
        "platform": platform,
        "title": localized_title or title or Path(final_path).stem,
        "author": "" if author == "NA" else author,
        "duration": duration_sec,
        "file_path": final_path,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Universal multi-platform video/audio fetcher for Siphon")
    parser.add_argument("input", help="URL or raw share text containing a URL")
    parser.add_argument("--out", type=Path, required=True, help="Destination folder for downloaded media")
    parser.add_argument("--mode", choices=["video", "audio"], default="video", help="Download full video or fast audio")
    parser.add_argument("--lang", choices=["en", "zh", "original"], default="en", help="Preferred audio track for multi-audio videos")
    args = parser.parse_args()

    url = extract_url(args.input)
    if not url:
        emit("RESULT", {"ok": False, "error": "No valid URL found in pasted text."})
        sys.exit(1)

    platform = detect_platform(url)
    try:
        if platform == "douyin":
            res = fetch_douyin(url, args.out, args.mode)
        elif platform == "xiaohongshu":
            # Prefer anonymous Playwright directly for rednote.com (yt-dlp redirects to /login)
            if "rednote.com" in url.lower():
                res = fetch_xiaohongshu_playwright(url, args.out)
            else:
                try:
                    res = fetch_ytdlp(url, platform, args.out, args.mode, args.lang)
                except Exception:
                    res = fetch_xiaohongshu_playwright(url, args.out)
        else:
            res = fetch_ytdlp(url, platform, args.out, args.mode, args.lang)
        emit("RESULT", res)
    except Exception as exc:
        emit("RESULT", {"ok": False, "platform": platform, "error": str(exc)})
        sys.exit(1)


if __name__ == "__main__":
    main()
