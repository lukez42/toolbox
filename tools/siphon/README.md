# Siphon

<p align="center">
  <img src="assets/siphon_icon.png" alt="Siphon App Icon" width="144" />
</p>

**Siphon** is a native macOS menu bar app and headless CLI for Apple Silicon that captures WeChat Channels (微信视频号) videos locally and transcribes them into clean text and timestamped subtitles using **Qwen3-ASR on Apple MLX** — 100% locally, at $0 cost, with zero WeChat account-ban risk.

---

## Features

- **Dual-option, zero-ban-risk WeChat Channels capture:** Runs [`wx_channels_download`](https://github.com/ltaoo/wx_channels_download) locally with a **unique, private per-machine Root CA** (`LocalWeChatProxyCA`) generated on your Mac. No WeChat cookies, logins, or unofficial APIs are touched — giving you **both** ways to save videos:
  1. **Inside WeChat Desktop:** Click the injected **Download** button right in the Channels video player.
  2. **Inside Siphon's `Feed` tab:** Every video you open in WeChat Channels passively appears in Siphon with one-click **Save** (video only) or **Transcribe** (download + MLX ASR) and live progress.
- **Universal Link Paste (`Link` tab):** Paste any URL or raw Chinese share text from **Douyin** (watermark-free MP4 & photo carousels via anonymous logged-out Chrome), **RedNote / Xiaohongshu** (video & photo carousels), **Bilibili** (chunked H.264+AAC MP4 or audio, including `/en/video/` links), **YouTube** (preferred language audio track, localized title, & **official captions fast-path**), or direct image links. Pasting a link automatically probes its **real available resolutions, audio tracks, and official captions (`⚡ CC`)** and adapts the dropdowns & action buttons dynamically.
- **Per-Post Bundled Output Folder (`~/Downloads/Siphon/<Title>/`):** Every video or photo post saves into its own self-contained bundle folder containing the media (`.mp4` or `01.jpg, 02.jpg, …`), **`post.md`** (title, author, URL, publish date, stats, full caption/description, and extracted `#hashtags`), **`metadata.json`**, and **`transcript.txt` / `.srt` / `.vtt`** when transcribed. Clicking **Save Media** and then **Transcribe** on the same link merges both cleanly into the exact same folder.
- **Fast local Apple Silicon transcription (MLX) OR External Cloud API:**
  - **Local MLX (`1.7B Pro` / `0.6B Fast`):** Runs `mlx-qwen3-asr` on the Metal GPU at $0 (`Qwen3-ASR-1.7B` ~12× real-time, `Qwen3-ASR-0.6B` ~25× real-time).
  - **External Cloud API (`Cloud ⚙`):** Provider-grouped multi-key vault with official brand icons for **Google Gemini**, **Groq**, **OpenAI**, **OpenRouter** (`Qwen3.8 Omni`, `Mistral Voxtral 24B`, `NVIDIA Nemotron 3 Omni Free`, `GPT Audio`), **Alibaba DashScope** (standard + dedicated workspace endpoints), **SiliconFlow**, and custom endpoints — with per-provider status dots and one-click **Test All**. Keys are stored locally in `~/Siphon/.api_keys.json` (`chmod 600`), never in `settings.json` or Git.
- **Multi-format output:** Generates `transcript.txt` (plain transcript), `transcript.srt` / `transcript.vtt` (forced-aligned subtitles via `Qwen3-ForcedAligner-0.6B` or official YouTube captions), `post.md`, and `metadata.json`.
- **Native macOS 26 Balanced Liquid Glass UI:** Built with Apple's native `NSGlassEffectView` (`.regular` style + luminous adaptive tint matching macOS 26 Notification banners for crisp contrast over both jet-black and pure-white windows, with graceful `NSVisualEffectView` fallback on macOS 14–15) + live menu bar progress indicators:
  - **Rising Liquid (`Wave`)**: Real-time liquid level rising inside the teardrop synced to download, merge, caption, and ASR progress.
  - **Corner Dot (`Dot`)**: Subtle breathing dot indicator.
- **Local file transcription:** Transcribe any local `.mp4`, `.mov`, `.m4a`, `.mp3`, `.wav`, or `.mkv` file directly from the app.
- **Auto-clipboard copy:** Automatically copies the completed transcript to your clipboard (toggleable).
- **Headless CLI mode:** Includes `scripts/watch_transcribe.py` if you prefer running the folder watcher in a terminal.

---

## Prerequisites

- **Mac:** Apple Silicon (M1 / M2 / M3 / M4) running **macOS 14.0+**
- **WeChat Desktop** (`/Applications/WeChat.app`) — only required for WeChat Channels capture (local file transcription works without it)
- **Xcode Command Line Tools** (`swiftc`, `openssl`, `curl`)
- **Homebrew** packages: `ffmpeg` (includes `ffprobe`), `yt-dlp`, and `uv`

Install prerequisites if you don't already have them:

```bash
xcode-select --install
brew install ffmpeg yt-dlp uv
```

---

## Install (One Command)

From this directory (`tools/siphon/`):

```bash
./setup.sh
```

What `setup.sh` does:
1. Verifies required CLI tools (`ffmpeg`, `ffprobe`, `uv`, `swiftc`, `openssl`, `curl`).
2. Creates a Python 3.12 virtualenv at `~/Siphon/.venv` and installs `mlx-qwen3-asr`.
3. Downloads the latest `darwin_arm64` release of `wx_channels_download` into `~/Siphon/tools/wx_channels_download/`.
4. Generates a **unique private Root CA** (`LocalWeChatProxyCA`) with `chmod 600` on its private key (never shared, never committed).
5. Writes `~/Siphon/tools/wx_channels_download/config.yaml` from [`config/wx_channels.example.yaml`](config/wx_channels.example.yaml).
6. Compiles, ad-hoc signs, and registers **`/Applications/Siphon.app`**.

> **Custom data directory:** Set `SIPHON_HOME=/path/to/dir ./setup.sh` to store runtime files somewhere other than `~/Siphon`.

### Rebuilding the App Only

After editing `Siphon.swift` or the icon, rebuild `/Applications/Siphon.app` without reinstalling dependencies:

```bash
./build_app.sh
# or with a custom runtime data directory:
./build_app.sh --data-dir /path/to/data
```

---

## How to Use

### 1. Launch Siphon

Open **Siphon** via Spotlight (`⌘ Space` → `Siphon`) or `/Applications/Siphon.app`. The teardrop icon appears in your macOS menu bar and opens the control panel.

### 2. First-Time Trust of Your Private Root CA (WeChat Capture Only)

The first time you toggle **WeChat Capture** on, macOS will ask for your administrator password to trust your locally generated `LocalWeChatProxyCA` certificate in the System Keychain. This is a one-time setup on your Mac so `wx_channels_download` can inject the download button into WeChat Desktop's Channels player.

### 3. Capture, Download & Transcribe WeChat Channels Videos

1. Toggle **Capture** **ON** in Siphon (Siphon automatically enables the local proxy while active and restores your Wi-Fi proxy settings when toggled off or quit).
2. Open any video in **WeChat Desktop → Channels (视频号)**.
3. Download using **either** option:
   - **Option A (Inside WeChat):** Click the injected **Download** button inside the video player → saves straight to your configured Download Folder (`~/Downloads/Siphon` by default). If **Auto** is ON, Siphon transcribes it automatically.
   - **Option B (Inside Siphon's `Feed` tab):** Switch to the **Feed** tab in Siphon, where every video you open in WeChat appears automatically with author, duration, size, and resolution. Click **Save** (video only) or **Transcribe** (download + local MLX transcription).
4. Finished `.txt` (+ optional `.srt` / `.vtt` / `.json`) transcripts are written to `~/Siphon/transcripts/` and copied to your clipboard.

> **Changing your download location:** Click **Change…** on the **Save To** row in Siphon's `Control` tab (or **Change Download Folder…** in the menu bar) to pick any folder on your Mac. Both WeChat-button downloads and Siphon Feed downloads automatically sync to it.

> **First transcription note:** The first run downloads the `Qwen3-ASR` model weights from Hugging Face (~1.2 GB for `0.6B`, ~3.5 GB for `1.7B`) into `~/.cache/huggingface/`. Subsequent runs are completely offline and instant.

### 4. Transcribe Any Local Audio/Video File

Click **Transcribe File…** in the Siphon panel (or drop files directly into `~/Siphon/inbox/`).

### 5. Headless CLI Mode (Optional)

Run the folder watcher or transcribe individual files without the GUI:

```bash
# Watch ~/Siphon/inbox with the fast 0.6B model and generate SRT/VTT/JSON subtitles
~/Siphon/.venv/bin/python scripts/watch_transcribe.py --watch --model 0.6b --srt

# Transcribe a single file directly with the high-accuracy 1.7B model
~/Siphon/.venv/bin/python scripts/watch_transcribe.py /path/to/video.mp4 --model 1.7b --srt
```

---

## Data & Source Layout

Source code stays in this repo; all runtime data, private keys, and outputs live cleanly in `~/Siphon/` (override with `SIPHON_HOME`):

```text
~/Siphon/
├── .venv/                            # Python 3.12 + mlx-qwen3-asr
├── inbox/                            # Drop folder & WeChat capture target
├── transcripts/                      # Generated .txt, .srt, .vtt, .json files
├── logs/                             # Capture & transcription logs
├── settings.json                     # Persisted GUI preferences
└── tools/wx_channels_download/
    ├── wx_video_download             # arm64 binary (downloaded by setup.sh)
    ├── config.yaml                   # Generated from config/wx_channels.example.yaml
    └── certs/
        ├── local_ca.pem              # Your machine's private Root CA cert
        └── local_ca.key              # Private key (chmod 600, never leaves Mac)
```

### Repo Files (`tools/siphon/`)

| File | Purpose |
| :--- | :--- |
| `Siphon.swift` | Native Cocoa menu bar app & Control Center panel |
| `setup.sh` | One-command Apple Silicon bootstrapper |
| `build_app.sh` | Compiles, signs, and registers `/Applications/Siphon.app` |
| `config/wx_channels.example.yaml` | Safe config template for `wx_channels_download` |
| `config/siphon_feed_hook.js` | Passive `WXU.onFeed` bridge forwarding opened videos to `127.0.0.1:2024` |
| `scripts/fetch_link.py` | Universal link resolver (Douyin, Xiaohongshu, Bilibili, YouTube) |
| `scripts/watch_transcribe.py` | Headless CLI folder watcher |
| `scripts/render_icon.swift` | Pure CoreGraphics generator for `assets/siphon_icon.png` |
| `assets/siphon_icon.png` & `SiphonIcon.icns` | App icon artwork and multi-resolution macOS icon bundle |

---

## Security & Privacy Notes

- **Private per-machine CA:** Unlike tools that ship a hardcoded public Root CA key shared across all users, Siphon generates a fresh RSA-2048 CA on your machine (`LocalWeChatProxyCA`, `chmod 600` on `local_ca.key`) that never leaves your Mac.
- **No credential caching:** Siphon never stores your macOS password or WeChat credentials.
- **Clean proxy teardown:** Turning off WeChat Capture or quitting Siphon immediately stops the local proxy and resets macOS Wi-Fi web proxy settings.
- **100% local inference:** Audio never leaves your machine — all ASR runs locally on Apple Silicon via MLX.

---

## Troubleshooting

### Internet feels stuck after an unexpected crash while Capture was ON
Reset your macOS Wi-Fi proxy manually:
```bash
networksetup -setwebproxystate Wi-Fi off
networksetup -setsecurewebproxystate Wi-Fi off
```

### WeChat Channels video doesn't show the Download button (or Feed stays empty)
1. Confirm **Capture** is toggled **ON** in Siphon.
2. **WeChat 4.2.x (`engineConfig.json`)**: If WeChat 4.2+ uses its built-in LiteApp engine for Channels, quit WeChat completely (`⌘Q`), back up `engineConfig.json` inside `~/Library/Containers/com.tencent.xinWeChat/Data/Documents/app_data/radium/`, and set `"handleFinder": false` inside `featureSwitch`.
3. **Clear LiteApp cache**: Quit WeChat completely (`⌘Q`) while Siphon Capture is **ON** (or turn Capture ON while WeChat is closed), wait 2 seconds so `wx_channels_download` clears the LiteApp SDK cache, then reopen WeChat and enter Channels fresh.
4. Verify `LocalWeChatProxyCA` is trusted in **Keychain Access → System** (or re-trust via CLI):
   ```bash
   sudo security add-trusted-cert -d -r trustRoot \
     -k /Library/Keychains/System.keychain \
     ~/Siphon/tools/wx_channels_download/certs/local_ca.pem
   ```

### Remove the Private Root CA Completely
```bash
sudo security delete-certificate -c "LocalWeChatProxyCA" /Library/Keychains/System.keychain
```

### Regenerate the App Icon from Source
```bash
swift scripts/render_icon.swift
```

---

## Roadmap

- Direct link paste for Douyin (watermark-free MP4/M4A), Xiaohongshu, Bilibili, and YouTube.
- Optional local LLM post-processing (punctuation cleanup, summary, script rewrite, and platform compliance check).
