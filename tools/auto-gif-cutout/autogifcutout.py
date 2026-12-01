#!/usr/bin/env python3
"""
autogifcutout.py (verbose + transparency-safe)

- Standalone CLI: input GIF -> transparent-background output GIF.
- Splits frames locally, segments subjects via rembg, preserves red hearts via HSV,
  fixes semi-transparent interiors, and writes a proper transparent GIF (no black box)
  using a reserved palette index and disposal=background.

Now prints CLEAR step-by-step info to the terminal.
"""

import argparse
import io
import sys
from typing import List, Tuple

import numpy as np
from PIL import Image, ImageSequence
import cv2
from rembg import remove, new_session


# -------------------------- helpers --------------------------

def log(msg: str):
    print(f"[auto-gif-cutout] {msg}", flush=True)


def pil_frame_to_rgb_np(im: Image.Image) -> np.ndarray:
    rgba = im.convert("RGBA")
    arr = np.array(rgba)  # HWC, RGBA
    rgb = arr[..., :3]
    return rgb, arr[..., 3]  # RGB, A


def make_subject_mask_png_bytes(pil_rgba: Image.Image, session, use_alpha_matting: bool) -> bytes:
    with io.BytesIO() as buf:
        pil_rgba.save(buf, format="PNG")
        data = buf.getvalue()
    return remove(
        data,
        session=session,
        only_mask=True,
        post_process_mask=False,
        alpha_matting=use_alpha_matting,
        alpha_matting_foreground_threshold=240,
        alpha_matting_background_threshold=10,
        alpha_matting_erode_structure_size=15
    )


def red_hearts_mask(rgb: np.ndarray, s_min: int, v_min: int, min_area: int) -> np.ndarray:
    hsv = cv2.cvtColor(rgb, cv2.COLOR_RGB2HSV)
    lower1 = np.array([0,   s_min, v_min], dtype=np.uint8)
    upper1 = np.array([10,  255,   255],   dtype=np.uint8)
    lower2 = np.array([170, s_min, v_min], dtype=np.uint8)
    upper2 = np.array([180, 255,   255],   dtype=np.uint8)
    mask = cv2.inRange(hsv, lower1, upper1) | cv2.inRange(hsv, lower2, upper2)

    if min_area <= 1:
        return mask

    num, labels, stats, _ = cv2.connectedComponentsWithStats(mask, 8)
    filt = np.zeros_like(mask)
    for i in range(1, num):
        if stats[i, cv2.CC_STAT_AREA] >= min_area:
            filt[labels == i] = 255
    return filt


def solid_alpha_from_union(subject_mask_u8: np.ndarray,
                           extra_mask_u8: np.ndarray,
                           feather_alpha: int = 200) -> np.ndarray:
    combined = cv2.max(subject_mask_u8, extra_mask_u8)

    # 1) binarize
    _, binary = cv2.threshold(combined, 127, 255, cv2.THRESH_BINARY)

    # 2) fill holes
    h, w = binary.shape[:2]
    ff = binary.copy()
    mask = np.zeros((h + 2, w + 2), np.uint8)
    cv2.floodFill(ff, mask, (0, 0), 255)
    holes = cv2.bitwise_not(ff)
    filled = cv2.bitwise_or(binary, holes)

    # 3) close small gaps
    kernel = np.ones((3, 3), np.uint8)
    filled = cv2.morphologyEx(filled, cv2.MORPH_CLOSE, kernel, iterations=1)

    # 4) 1px feather
    eroded = cv2.erode(filled, kernel, iterations=1)
    dilated = cv2.dilate(filled, kernel, iterations=1)
    edge = cv2.subtract(dilated, eroded)

    alpha = np.zeros_like(filled, dtype=np.uint8)
    alpha[filled == 255] = 255
    if feather_alpha > 0:
        alpha[edge == 255] = np.clip(feather_alpha, 1, 255)
    return alpha


def extract_gif_frames(im: Image.Image) -> Tuple[List[Image.Image], List[int]]:
    frames_rgba = []
    durations = []
    for frame in ImageSequence.Iterator(im):
        durations.append(frame.info.get("duration", 50))  # ms
        frames_rgba.append(frame.convert("RGBA"))
    return frames_rgba, durations


def rgba_to_gif_palette_with_transparency(im_rgba: Image.Image,
                                          trans_color=(1, 0, 1)) -> Image.Image:
    """
    Convert RGBA -> P with a guaranteed transparent index by using a sentinel color.
    - All fully transparent pixels are set to 'trans_color' before quantization.
    - After quantization, we locate (or enforce) that color's index and mark it as transparent.
    """
    w, h = im_rgba.size
    alpha = im_rgba.getchannel("A")

    # Start with a flat RGB background of trans_color, then paste original using alpha
    bg = Image.new("RGB", (w, h), trans_color)
    fg_rgb = im_rgba.convert("RGB")
    bg.paste(fg_rgb, mask=alpha)

    # Quantize to 256 colors (full palette)
    p = bg.convert("P", palette=Image.ADAPTIVE, colors=256)

    # Find the palette index matching trans_color; if missing, force it to index 255
    pal = p.getpalette()
    idx = None
    for i in range(256):
        r, g, b = pal[3*i:3*i+3]
        if (r, g, b) == trans_color:
            idx = i
            break
    if idx is None:
        pal[-3:] = list(trans_color)
        p.putpalette(pal)
        idx = 255

    p.info["transparency"] = idx
    p.info["disposal"] = 2
    return p


# -------------------------- pipeline --------------------------

def process_gif(in_path: str,
                out_path: str,
                model: str = "isnet-general-use",
                alpha_matting: bool = False,
                keep_hearts: bool = True,
                red_s_min: int = 100,
                red_v_min: int = 60,
                red_min_area: int = 20,
                feather_alpha: int = 200,
                keep_fps: bool = True,
                override_delay_cs: int = None) -> None:

    log(f"Loading input GIF: {in_path}")
    try:
        im = Image.open(in_path)
    except Exception as e:
        print(f"[ERROR] Failed to open GIF: {e}", file=sys.stderr)
        sys.exit(1)

    log("Extracting frames and durations")
    src_frames_rgba, src_durations_ms = extract_gif_frames(im)
    total = len(src_frames_rgba)
    if not total:
        print("[ERROR] No frames found in GIF.", file=sys.stderr)
        sys.exit(1)
    log(f"Found {total} frames")

    log(f"Initializing segmentation model: {model}")
    session = new_session(model)

    out_pal_frames: List[Image.Image] = []
    for i, pil_rgba in enumerate(src_frames_rgba, 1):
        log(f"[{i}/{total}] Segmenting subjects (bear+rabbit)")
        subj_mask_bytes = make_subject_mask_png_bytes(pil_rgba, session, alpha_matting)
        subj_mask = Image.open(io.BytesIO(subj_mask_bytes)).convert("L")
        subj_mask_np = np.array(subj_mask)

        log(f"[{i}/{total}] Detecting/keeping red hearts")
        rgb_np, _ = pil_frame_to_rgb_np(pil_rgba)
        hearts_mask_np = red_hearts_mask(rgb_np, red_s_min, red_v_min, red_min_area) if keep_hearts else np.zeros_like(subj_mask_np)

        log(f"[{i}/{total}] Building solid alpha (binarize + fill holes + feather)")
        alpha = solid_alpha_from_union(subj_mask_np, hearts_mask_np, feather_alpha=feather_alpha)

        log(f"[{i}/{total}] Compositing RGBA and quantizing palette with true transparency")
        rgb_arr = np.array(pil_rgba.convert("RGB"))
        rgba = np.dstack([rgb_arr, alpha])
        pal_frame = rgba_to_gif_palette_with_transparency(Image.fromarray(rgba, mode="RGBA"))
        out_pal_frames.append(pal_frame)

    if keep_fps or override_delay_cs is None:
        durations_ms = src_durations_ms
        log("Keeping original frame durations")
    else:
        durations_ms = [override_delay_cs * 10] * len(out_pal_frames)
        log(f"Using override delay: {override_delay_cs} cs per frame")

    first, others = out_pal_frames[0], out_pal_frames[1:]
    log(f"Writing output GIF with disposal=background: {out_path}")
    first.save(
        out_path,
        save_all=True,
        append_images=others,
        loop=0,
        duration=durations_ms,
        transparency=first.info.get("transparency", 0),
        disposal=2,
        optimize=False
    )
    log("Done ✔")


def parse_args():
    ap = argparse.ArgumentParser(description="Standalone GIF background remover (AI + rules).")
    ap.add_argument("--input", required=True, help="Path to input GIF.")
    ap.add_argument("--output", required=True, help="Path to output transparent GIF.")
    ap.add_argument("--model", default="isnet-general-use",
                    choices=["isnet-general-use", "u2net", "u2netp"],
                    help="rembg model to use.")
    ap.add_argument("--alpha-matting", action="store_true",
                    help="Enable alpha matting in rembg (slower, softer edges).")
    ap.add_argument("--no-hearts", action="store_true",
                    help="Disable red-heart preservation mask.")
    ap.add_argument("--red-s-min", type=int, default=100, help="HSV S minimum for red mask.")
    ap.add_argument("--red-v-min", type=int, default=60, help="HSV V minimum for red mask.")
    ap.add_argument("--red-min-area", type=int, default=20, help="Minimum area (px) for red blobs.")
    ap.add_argument("--feather-alpha", type=int, default=200, help="Alpha value for 1px feather on edges (0-255).")
    ap.add_argument("--keep-fps", action="store_true",
                    help="Keep original frame durations (default True).")
    ap.add_argument("--delay", type=int, default=None,
                    help="Override delay in centiseconds (applies if --keep-fps not set).")
    return ap.parse_args()


def main():
    args = parse_args()
    process_gif(
        in_path=args.input,
        out_path=args.output,
        model=args.model,
        alpha_matting=args.alpha_matting,
        keep_hearts=not args.no_hearts,
        red_s_min=args.red_s_min,
        red_v_min=args.red_v_min,
        red_min_area=args.red_min_area,
        feather_alpha=args.feather_alpha,
        keep_fps=args.keep_fps or (args.delay is None),
        override_delay_cs=args.delay
    )


if __name__ == "__main__":
    main()
