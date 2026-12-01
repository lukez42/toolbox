# Toolbox

A personal monorepo of small, self-contained software utilities, macOS apps, browser extensions, and automation scripts.

Every tool lives in its own folder under `tools/<name>/` with everything needed to understand, install, run, and troubleshoot it in isolation.

---

## Tools Catalog

| Tool | What it does | Platform | Interface | Quick Start |
| :--- | :--- | :--- | :--- | :--- |
| **[Siphon](tools/siphon/README.md)** | Local WeChat Channels video capture + Apple Silicon MLX (`Qwen3-ASR`) Chinese/multilingual transcription to `.txt`, `.srt`, `.vtt`, and `.json`. Zero cloud cost, zero account-ban risk. | macOS 14+ (Apple Silicon) | Native macOS Menu Bar App + CLI | `cd tools/siphon && ./setup.sh` |
| **[MindMap Engine](tools/mindmap-engine/README.md)** | Zero-dependency HTML5/SVG mind map renderer. Paste Markdown (`##` headers & nested bullets) to get an interactive mind map + razor-sharp 2518px PNG export. | Any Browser | Standalone `index.html` | `open tools/mindmap-engine/index.html` |
| **[YouTube Summary AI](tools/youtube-summary/README.md)** | Browser extension that summarizes YouTube videos on-demand using Google Gemini AI, with right-click context menu and offline `.txt` export. | Chrome / Firefox | Browser Extension | Load `tools/youtube-summary/chrome` unpacked in `chrome://extensions` |
| **[Uber Eats Offer Calculator](tools/ubereats-offer-cal-automation/README.md)** | Tampermonkey/Violentmonkey userscript that automates extracting and calculating BOGO offer data from Uber Eats Manager with dual-mode UI & water-fill progress. | Any Browser | Userscript (Tampermonkey) | Install `tools/ubereats-offer-cal-automation/Tampermonkey/offer_cal_automation.user.js` |
| **[Auto GIF Cutout](tools/auto-gif-cutout/README.md)** | AI-assisted background removal for animated GIFs and PNG sequences with proper frame disposal (no ghosting) and true transparency. | macOS / Linux / Windows | Python CLI | `cd tools/auto-gif-cutout && pip install -r requirements.txt` |
| **[Audio Subtitle Lab](tools/audio-subtitle-lab/README.md)** | Modular Bash + Python workflow to split long audio/SRTs into 20-minute chunks, batch-transcribe with Whisper, and merge continuous timestamps. | macOS / Linux | Bash + Python CLI | See `tools/audio-subtitle-lab/README.md` |
| **[LinkedIn Experience Digger](tools/linkedin-exp-digger/README.md)** | Automates extracting latest employment history from LinkedIn profile URLs in a CSV using macOS UI automation + local Ollama LLMs. | macOS (AppleScript + Ollama) | Python / TypeScript CLI | See `tools/linkedin-exp-digger/README.md` |
| **[Reverse PDF](tools/reverse-pdf/README.md)** | Reverses PDF page order without quality loss — includes standalone Python scripts (`pdfrw` / `PyPDF2`) and a macOS Finder Quick Action workflow. | macOS / Cross-platform | Python CLI + Finder Quick Action | `python3 tools/reverse-pdf/src/reverse_pdf_pdfrw.py file.pdf` |

---

## Repository Structure

```text
toolbox/
├── README.md                              # Master catalog of all tools
├── _template/                             # Starter README template for new tools
│   └── README.md
└── tools/
    ├── audio-subtitle-lab/                # Split, Whisper-batch, and merge SRTs
    ├── auto-gif-cutout/                   # Animated GIF AI background remover
    ├── linkedin-exp-digger/               # LinkedIn CSV employment extractor (Ollama)
    ├── mindmap-engine/                    # Zero-dependency Markdown → SVG/PNG mind maps
    ├── reverse-pdf/                       # Lossless PDF page reverser + Finder Quick Action
    ├── siphon/                            # Native macOS WeChat Channels capture + MLX ASR
    ├── ubereats-offer-cal-automation/     # Uber Eats Manager BOGO userscript
    └── youtube-summary/                   # Gemini-powered YouTube summary extension
```

### Conventions

- **Self-explanatory by default:** Every tool folder has a `README.md` with clear **Prerequisites**, **Install**, **Usage**, **Data/Config Layout**, and **Troubleshooting** sections.
- **No personal paths or secrets in Git:** Tools resolve runtime data relative to `~` (e.g., `~/Siphon`) or an environment variable override. Private keys, certs, downloaded media, virtual environments, and logs are gitignored and never committed.
- **One-command setup where possible:** Prefer a `setup.sh` (or `Makefile`) that checks prerequisites and installs cleanly on a fresh machine.

---

## Adding a New Tool

1. Create a folder under `tools/<tool-name>/`.
2. Copy the starter documentation template:
   ```bash
   cp _template/README.md tools/<tool-name>/README.md
   ```
3. Add your source code, scripts, and a safe `config.example.*` (never commit real secrets or personal paths).
4. Add a row for the tool to the **Tools Catalog** table at the top of this file.
