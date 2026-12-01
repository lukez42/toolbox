# auto-gif-cutout

AI-assisted background removal for animated GIFs (and PNG frame sequences).  
Preserves multiple foreground objects (e.g., **bear**, **rabbit**, and **red hearts**) and exports a transparent GIF with correct **disposal** (no overlaps/ghosting) and a **true transparent index** (no black box).

---

## 📂 Your Project Layout (as provided)

```
.
├── autogifcutout.py
├── brown-bear.gif
├── gifs
│   ├── brown-bear.gif
│   ├── cute-cuddle.gif
│   ├── funny-clingy.gif
│   ├── giphy.gif
│   ├── hug-milk-and-mocha.gif
│   ├── love-you-kiss.gif
│   ├── love.gif
│   ├── mike-quintaine-heart.gif
│   ├── tkthao219-bubududu (1).gif
│   └── tkthao219-bubududu.gif
├── out_transparent.gif
├── README.md
└── requirements.txt
```

You can run the CLI from the repository root and point `--input` to any GIF in `./` or `./gifs/`.

---

## 🚀 Setup with Conda

```bash
# 1) Create & activate environment
conda create -n gifcutout python=3.11 -y
conda activate gifcutout

# 2) Install dependencies
pip install -r requirements.txt
```

`requirements.txt`:
```
rembg
pillow
opencv-python
numpy
tqdm
```

> If your platform has issues with GUI backends, swap `opencv-python` for `opencv-python-headless`.

---

## ▶️ One-off Run Examples

```bash
# From project root

# Process the root GIF and write to root
python autogifcutout.py --input brown-bear.gif --output out_transparent.gif

# Process a GIF inside gifs/ and write a named output
python autogifcutout.py --input gifs/love.gif --output gifs/love_transparent.gif
```

**Useful flags**
- `--alpha-matting` for softer edges (slower)
- `--model isnet-general-use|u2net|u2netp`
- `--no-hearts` to disable the red-heart preservation
- `--red-s-min 80 --red-v-min 40` if hearts are faint
- `--feather-alpha 220` to soften edges more
- `--delay 5` to force 50ms/frame (if you don’t want original timing)

---

## 🌀 Batch Process Everything in `gifs/`

**Bash (macOS/Linux):**
```bash
mkdir -p gifs/out
for f in gifs/*.gif; do
  base=$(basename "$f" .gif)
  python autogifcutout.py --input "$f" --output "gifs/out/${base}_transparent.gif"
done
```

**PowerShell (Windows):**
```powershell
New-Item -ItemType Directory -Force -Path gifs/out | Out-Null
Get-ChildItem gifs -Filter *.gif | ForEach-Object {
  $base = $_.BaseName
  python autogifcutout.py --input $_.FullName --output ("gifs/out/{0}_transparent.gif" -f $base)
}
```

> The script reads the input GIF, segments subjects with `rembg`, preserves red hearts via HSV, fixes semi-transparent interiors, and writes a transparent GIF with `disposal=background` to avoid overlaps.

---

## 🧠 How It Works (Quick)

1. **Subject mask (AI)** via `rembg` (ISNet/U²Net).  
2. **Red mask** via HSV (two red hue bands) for hearts/dots.  
3. **Mask union** → **binarize** → **fill holes** → **close gaps** → **1px feather** for edges.  
4. **Palette quantization with true transparency** (reserve sentinel color & mark its index as transparent).  
5. **GIF writer** saves with **disposal=background** so each frame clears the previous one.

---

## 🔧 Tuning & Troubleshooting

- **Black square background** → fixed in writer by reserving a transparency index.
- **Overlaps/ghosting** → ensured by disposal=background; if another tool re-encodes, preserve disposal=2.
- **Gray belly / missing white** → interior binarize + hole-fill; try `--alpha-matting` for haloed edges.
- **Missing hearts** → lower `--red-s-min`/`--red-v-min` or `--red-min-area`.
- **Performance** → try `--model u2netp` on low spec machines.

---

## 🗺️ Roadmap

- [ ] Single-file binary via PyInstaller
- [ ] Config file & presets
- [ ] GUI preview/brush refinements
- [ ] Web API mode
- [ ] GPU/ONNX acceleration

---

## 🤝 Contributing

PRs welcome. If a GIF fails, open an issue with:
- the GIF (or a single frame),  
- command used, output sample, and environment details.

---

## 📄 License

MIT (see `LICENSE`).
