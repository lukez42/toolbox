# 🎧 Audio Subtitle Lab

A modular workflow for creating, cleaning, and merging subtitles using **ChatGPT**, **Whisper**, and **CapCut**.  
ChatGPT (GPT‑5) serves as the **final source of truth** for caption accuracy and polish,  
while Whisper provides open‑source automatic speech recognition (ASR) on‑device (Apple Silicon optimized).

---

## 📁 Project Structure

```
audio-subtitle-lab/
├── audio.MP3                  # Original long-form audio
├── audio.srt                  # Original captions (from CapCut or another source)
│
├── scripts/
│   ├── split_audio_srt.sh     # Splits audio + SRT into 20‑min chunks
│   └── merge_srt.sh           # Merges corrected or Whisper SRTs into one
│
├── models/
│   ├── asr_to_srt.py          # Run Whisper transcription on chunks
│   ├── run_whisper_batch.sh   # Batch process all parts with Whisper
│   └── rel2abs_and_merge.py   # Rebuild continuous timeline from REL SRTs
│
├── segments/
│   ├── audio_parts/           # 20‑min split audio segments (audio_part_XXX.mp3)
│   ├── srt_parts/             # Matching split SRTs (audio_part_XXX_rel.srt)
│   ├── srt_abs/               # Absolute-timed SRTs (for validation)
│   ├── srt_whisper/           # Whisper-generated SRTs (audio_part_XXX_rel_whisper.srt)
│   └── corrected/             # ChatGPT‑corrected SRTs (audio_part_XXX_rel_corrected.srt)
│
├── README.md
└── models/                    # Python tools for ASR and merging
```

---

## 🧩 Workflow Overview

### 1️⃣ Split the source files

Splits the original audio and its subtitles into 20‑minute chunks with matching relative SRT files.

```bash
cd ~/Downloads/audio-subtitle-lab
./scripts/split_audio_srt.sh
```

Output:
```
segments/audio_parts/audio_part_000.mp3
segments/srt_parts/audio_part_000_rel.srt
...
```

---

### 2️⃣ Generate Whisper subtitles (optional baseline)

Run local transcription using **faster‑whisper** optimized for Apple Silicon.

```bash
conda activate whisper-mac
./models/run_whisper_batch.sh
```

Output:
```
segments/srt_whisper/audio_part_000_rel_whisper.srt
segments/srt_whisper/audio_part_001_rel_whisper.srt
...
```

---

### 3️⃣ Upload to ChatGPT (for correction)

For each pair:
- Upload `audio_part_XXX.mp3` and its corresponding SRT file (`_rel_whisper.srt` or `_rel.srt`).
- Use the ChatGPT prompt to:
  1. Fix capitalization and punctuation.
  2. Correct obvious misrecognitions (especially names like *Bryony*).
  3. Preserve SRT timing but adjust if major offsets exist.

ChatGPT outputs → save as:
```
segments/corrected/audio_part_XXX_rel_corrected.srt
```

---

### 4️⃣ Merge all corrected subtitles

Combine all corrected SRTs into one continuous timeline with absolute timestamps.

```bash
./scripts/merge_srt.sh
```

Default output:
```
chatgpt_merged_abs.srt
```

Custom usage:
```bash
./scripts/merge_srt.sh segments/corrected 900 my_final_subs.srt
```

---

## 🧠 Whisper Options (advanced)

You can pass extra flags to `asr_to_srt.py` directly:

```bash
python models/asr_to_srt.py segments/audio_parts/audio_part_000.mp3   --language en --vad --condition-on-previous-text   --model large-v3 --compute-type int8_float16
```

Outputs → `segments/srt_whisper/audio_part_000_rel_whisper.srt`

---

## ⚙️ Dependencies

### macOS (Apple Silicon)
```bash
brew install ffmpeg
conda create -n whisper-mac python=3.10
conda activate whisper-mac
pip install faster-whisper
```

Optional (for development):
```bash
pip install numpy tqdm rich
```

---

## 💡 Design Notes

- **ChatGPT is the single source of truth** for final corrected subtitles.
- **Whisper** provides fast, local transcription baseline.
- **CapCut** serves as a visual reference and initial timestamp alignment.
- The project is modular: you can reuse any step for other transcription projects.
- The `_rel` vs `_abs` distinction helps align subtitles easily when splitting/merging.

---

## 🧾 Example File Naming Summary

| Type | Folder | Example Name |
|------|---------|--------------|
| Original Audio | root | `audio.MP3` |
| Split Audio | `segments/audio_parts/` | `audio_part_000.mp3` |
| Split SRT | `segments/srt_parts/` | `audio_part_000_rel.srt` |
| Whisper Output | `segments/srt_whisper/` | `audio_part_000_rel_whisper.srt` |
| ChatGPT Corrected | `segments/corrected/` | `audio_part_000_rel_corrected.srt` |
| Final Merged | root | `chatgpt_merged_abs.srt` |

---

## ✅ Quick Recap

1. **Split**
   ```bash
   ./scripts/split_audio_srt.sh
   ```
2. **Whisper (optional)**
   ```bash
   ./models/run_whisper_batch.sh
   ```
3. **ChatGPT Correction**
   Upload each audio + SRT pair → corrected `.srt`
4. **Merge**
   ```bash
   ./scripts/merge_srt.sh
   ```

---

## 🧭 Future Enhancements
- Add sentence capitalization + name correction post-processing (`--capitalize-sentences`, `--name-map`)  
- Integrate automatic timestamp alignment validator  
- Add GUI/CLI for end-to-end automation  

---

**Author:** Maintained by Luke  
**Platform:** macOS (Apple Silicon recommended)  
**Version:** 1.1.0  
**License:** MIT
