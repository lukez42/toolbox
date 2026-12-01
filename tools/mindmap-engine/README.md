# 🧠 MindMap Engine

A **zero-dependency, ultra-high-resolution SVG mind map renderer** built in pure HTML + JavaScript. Drop in any structured Markdown and get a stunning, interactive mind map — exportable as a pixel-perfect 2518px PNG in one click.

## ✨ Features

- **Zero dependencies** — Pure HTML5/SVG/JS, no npm, no bundler, no frameworks.
- **Standard Markdown input** — Feed it `##` headers and `- ` nested bullet lists. Works out of the box.
- **Dynamic layout engine** — Fully automatic hierarchical positioning with a bottom-up stacking algorithm that perfectly centers every parent node between its children.
- **Ultra-high-res PNG export** — Dynamic scale targeting (2518px baseline width), always razor-sharp regardless of content size.
- **Always light-mode exports** — Professional white-background exports even when viewing in dark mode.
- **Cascading hierarchy** — Node circles shrink proportionally with each tree level, giving an elegant visual hierarchy.
- **Elongated Bezier curves** — Sweeping, graceful connection lines with per-level color coding.
- **Auto-fit & auto-center** — Automatically scales and centers the full mind map on load for any screen size.
- **Pinch & pan** — Full touch and mouse gestures for zoom and panning.
- **One-click export** — Native browser `<a>` download trigger. No modals, no right-click needed.

## 🚀 Quick Start

No installation required. Just open `index.html` in any modern browser.

```bash
# Clone the repo
git clone https://github.com/your-username/mindmap-engine.git
cd mindmap-engine

# Open directly
open index.html
```

## 📋 Usage

Call `renderMindmap()` with any standard Markdown string:

```javascript
renderMindmap(`## 🎯 My Topic
- Branch One
  - Sub-item A
  - Sub-item B
    - Deep leaf
- Branch Two
  - Sub-item C
## 🔑 Key Takeaways
- Point one
- Point two
`);
```

### Input Format

| Syntax | Level |
|--------|-------|
| `## Heading` | Top-level branch (Level 1) |
| `- Item` | Sub-item (Level 2) |
| `  - Item` | Nested sub-item (Level 3) |
| `    - Item` | Deep leaf (Level 4+) |

Use standard 2-space indentation for nested bullets.

## 🎨 Export

Click the **"Export to PNG"** button in the bottom-right corner. The file is saved directly to your Downloads folder as `mindmap.png` at **2518px width** (Retina-grade).

## 🛠 Architecture

```
index.html
├── CSS            → Apple HIG theming, animations, button styles
└── JavaScript
    ├── parseTextToAST()   → Markdown → AST (Abstract Syntax Tree)
    ├── buildDOM()         → AST → SVG elements
    ├── measureTextDOM()   → Exact text width measurement via DOM
    ├── layoutNodes()      → Bottom-up auto-centering layout algorithm
    ├── updateDOM()        → Hardware-accelerated DOM sync + Bezier curves
    ├── exportPNG()        → Ultra-high-res rasterization pipeline
    └── renderMindmap()    → Public API — call this with your markdown
```

## 📐 Technical Highlights

- **Bottom-up stacking layout**: Each parent is positioned at the exact midpoint of its first and last child's Y-coordinates — not the bounding box centroid.
- **Dynamic export scaling**: `exportScale = 2518 / logicalWidth` — the export engine auto-zooms to hit the target resolution, so font sizes appear consistent and large regardless of content density.
- **Export-time light mode enforcement**: The PNG export always injects a hard-coded `#FFFFFF` background, bypassing the OS dark mode preference.

## 📄 License

MIT License — free to use, modify, and distribute.

---

*Built with ❤️ using zero dependencies.*
