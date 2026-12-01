# Toolbox

A personal monorepo of small, self-contained software utilities, macOS apps, and automation scripts.

Every tool lives in its own folder under `tools/<name>/` with everything needed to understand, install, run, and troubleshoot it in isolation.

---

## Tools Catalog

| Tool | What it does | Platform | Interface | Quick Start |
| :--- | :--- | :--- | :--- | :--- |
| **[Siphon](tools/siphon/README.md)** | Local WeChat Channels video capture + Apple Silicon MLX (`Qwen3-ASR`) Chinese/multilingual transcription to `.txt`, `.srt`, `.vtt`, and `.json`. Zero cloud cost, zero account-ban risk. | macOS 14+ (Apple Silicon) | Native macOS Menu Bar App + Headless CLI | `cd tools/siphon && ./setup.sh` |

*(More mini-tools will be added here as they are migrated or built.)*

---

## Repository Structure

```text
toolbox/
├── README.md                  # You are here — master catalog of all tools
├── _template/                 # Starter README template for adding new tools
│   └── README.md
└── tools/
    └── siphon/                # Each tool is completely self-contained
        ├── README.md          # Full install, usage, config, and troubleshooting guide
        ├── setup.sh           # One-command bootstrapper
        ├── build_app.sh       # Native app compiler (if applicable)
        └── ...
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
