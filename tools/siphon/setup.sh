#!/bin/zsh
# One-command macOS (Apple Silicon) installer for Siphon.
# Bootstraps internal engine in ~/Siphon (.venv + mlx-qwen3-asr + playwright, wx_channels_download,
# private per-machine Root CA), creates unified output folder ~/Downloads/Siphon/{Videos,Images,Transcripts},
# and builds /Applications/Siphon.app.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SIPHON_HOME="${SIPHON_HOME:-$HOME/Siphon}"
OUTPUT_DIR="${SIPHON_OUTPUT_DIR:-${SIPHON_DOWNLOAD_DIR:-$HOME/Downloads/Siphon}}"
VIDEOS_DIR="$OUTPUT_DIR/Videos"
IMAGES_DIR="$OUTPUT_DIR/Images"
TRANSCRIPTS_DIR="$OUTPUT_DIR/Transcripts"
WX_DIR="$SIPHON_HOME/tools/wx_channels_download"
CERT_DIR="$WX_DIR/certs"

echo "==> Setting up Siphon engine in $SIPHON_HOME"
echo "==> Unified output folder: $OUTPUT_DIR (Videos/ + Images/ + Transcripts/)"
mkdir -p "$SIPHON_HOME"/{inbox,logs} "$CERT_DIR" "$VIDEOS_DIR" "$IMAGES_DIR" "$TRANSCRIPTS_DIR"

# 1. Check prerequisites
for bin in ffmpeg ffprobe uv swiftc openssl curl; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "ERROR: Missing required dependency '$bin'." >&2
    echo "Install prerequisites on macOS with:" >&2
    echo "  xcode-select --install" >&2
    echo "  brew install ffmpeg uv" >&2
    exit 1
  fi
done

# 2. Set up Python 3.12 virtualenv + mlx-qwen3-asr + playwright + latest yt-dlp
if [[ ! -x "$SIPHON_HOME/.venv/bin/mlx-qwen3-asr" ]]; then
  echo "==> Installing mlx-qwen3-asr, playwright, and yt-dlp into $SIPHON_HOME/.venv..."
  uv venv --python 3.12 "$SIPHON_HOME/.venv"
  uv pip install --python "$SIPHON_HOME/.venv/bin/python" -U mlx-qwen3-asr playwright yt-dlp
else
  echo "==> Ensuring playwright and latest yt-dlp are installed in $SIPHON_HOME/.venv..."
  uv pip install --python "$SIPHON_HOME/.venv/bin/python" -U playwright yt-dlp >/dev/null
fi

# 3. Download latest Apple Silicon wx_channels_download release (if missing)
if [[ ! -x "$WX_DIR/wx_video_download" ]]; then
  echo "==> Downloading latest wx_channels_download (darwin_arm64)..."
  python3 - "$WX_DIR" <<'PY'
import json, os, subprocess, sys, urllib.request
wx_dir = sys.argv[1]
req = urllib.request.Request(
    "https://api.github.com/repos/ltaoo/wx_channels_download/releases/latest",
    headers={"User-Agent": "siphon-setup"},
)
rel = json.loads(urllib.request.urlopen(req, timeout=20).read())
asset = next(a for a in rel["assets"] if "darwin_arm64" in a["name"])
zip_path = os.path.join(wx_dir, asset["name"])
subprocess.run(["curl", "-fSL", "-o", zip_path, asset["browser_download_url"]], check=True)
subprocess.run(["unzip", "-o", zip_path, "-d", wx_dir], check=True)
os.remove(zip_path)
PY
  chmod +x "$WX_DIR/wx_video_download"
  xattr -d com.apple.quarantine "$WX_DIR/wx_video_download" 2>/dev/null || true
else
  echo "==> wx_video_download already present."
fi

# 4. Generate a unique private per-machine Root CA (never leaves this Mac)
if [[ ! -f "$CERT_DIR/local_ca.key" || ! -f "$CERT_DIR/local_ca.pem" ]]; then
  echo "==> Generating private per-machine Root CA (LocalWeChatProxyCA)..."
  openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$CERT_DIR/local_ca.key" \
    -out "$CERT_DIR/local_ca.pem" \
    -days 3650 \
    -subj "/CN=LocalWeChatProxyCA/O=PersonalLocalProxy" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign,digitalSignature" 2>/dev/null
  chmod 600 "$CERT_DIR/local_ca.key"
else
  echo "==> Existing private Root CA preserved."
fi

# 5. Write wx_channels_download config.yaml if missing (Siphon.app keeps hook + Videos dir synced)
if [[ ! -f "$WX_DIR/config.yaml" ]]; then
  sed \
    -e "s|__DOWNLOAD_DIR__|$VIDEOS_DIR|g" \
    -e "s|__CERT_PEM__|$CERT_DIR/local_ca.pem|g" \
    -e "s|__CERT_KEY__|$CERT_DIR/local_ca.key|g" \
    "$SCRIPT_DIR/config/wx_channels.example.yaml" > "$WX_DIR/config.yaml"
  echo "==> Created $WX_DIR/config.yaml"
fi

# 6. Build /Applications/Siphon.app
"$SCRIPT_DIR/build_app.sh" --data-dir "$SIPHON_HOME"

echo ""
echo "Done! Launch Siphon from Spotlight or /Applications/Siphon.app."
echo "Unified output folder: $OUTPUT_DIR (Videos/ + Transcripts/) — changeable anytime inside Siphon."
echo "Note: On first WeChat Capture activation, macOS will ask to trust your private LocalWeChatProxyCA cert."
