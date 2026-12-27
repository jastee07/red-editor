#!/usr/bin/env python3
"""Writes app/mac/AppIcon.png, the 1024×1024 macOS icon for Red.

Run from the repo root:  pip install pillow numpy && python3 app/mac/make_icon.py

The picture is drawn at 4× and scaled down so the squircle, tracks and playhead stay sharp.
"""
from __future__ import annotations

import pathlib

import numpy as np
from PIL import Image, ImageFilter

SIZE = 1024
SCALE = 4
CANVAS = SIZE * SCALE

# Apple's macOS icon grid: an 824 pt squircle centred on a 1024 pt canvas.
BODY = 824 * SCALE
RADIUS = 185 * SCALE
ORIGIN = (CANVAS - BODY) // 2


def rgb(hex_color: int) -> np.ndarray:
    return np.array(
        [((hex_color >> 16) & 255) / 255.0, ((hex_color >> 8) & 255) / 255.0, (hex_color & 255) / 255.0],
        dtype=np.float32,
    )


BG_TOP = rgb(0x1A1A1E)
BG_BOTTOM = rgb(0x0E0E11)
BORDER = rgb(0x4A4A52)
TRACK = rgb(0x2C2E33)
CLIP = rgb(0xECEAE6)
CLIP_DIM = rgb(0xA4A7AE)
PLAYHEAD = rgb(0xFF3B30)
PLAYHEAD_DEEP = rgb(0xE53935)


def sdf_rounded_rect(
    xs: np.ndarray, ys: np.ndarray, x0: float, y0: float, x1: float, y1: float, radius: float
) -> np.ndarray:
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    hw = (x1 - x0) * 0.5 - radius
    hh = (y1 - y0) * 0.5 - radius
    dx = np.abs(xs - cx) - hw
    dy = np.abs(ys - cy) - hh
    ox = np.maximum(dx, 0.0)
    oy = np.maximum(dy, 0.0)
    return np.sqrt(ox * ox + oy * oy) + np.minimum(np.maximum(dx, dy), 0.0) - radius


def coverage(sdf: np.ndarray) -> np.ndarray:
    return np.clip(0.5 - sdf, 0.0, 1.0)


def over(dst: np.ndarray, colour: np.ndarray, alpha: np.ndarray) -> None:
    a = alpha[..., None]
    dst[..., :3] = colour * a + dst[..., :3] * (1.0 - a)
    dst[..., 3:4] = a + dst[..., 3:4] * (1.0 - a)


def fill_round_rect(
    dst: np.ndarray,
    xs: np.ndarray,
    ys: np.ndarray,
    box: tuple[float, float, float, float],
    radius: float,
    colour: np.ndarray,
    clip: np.ndarray,
) -> None:
    over(dst, colour, coverage(sdf_rounded_rect(xs, ys, *box, radius)) * clip)


def draw_icon() -> Image.Image:
    ys, xs = np.mgrid[0:CANVAS, 0:CANVAS].astype(np.float32)
    xs = xs + 0.5
    ys = ys + 0.5

    x0 = float(ORIGIN)
    y0 = float(ORIGIN)
    x1 = float(ORIGIN + BODY)
    y1 = float(ORIGIN + BODY)
    body = coverage(sdf_rounded_rect(xs, ys, x0, y0, x1, y1, float(RADIUS)))

    img = np.zeros((CANVAS, CANVAS, 4), dtype=np.float32)

    # Soft drop shadow under the squircle.
    shadow = coverage(sdf_rounded_rect(xs, ys - 18 * SCALE, x0, y0, x1, y1, float(RADIUS)))
    shadow_img = Image.fromarray((shadow * 255).astype(np.uint8), mode="L")
    shadow_img = shadow_img.filter(ImageFilter.GaussianBlur(radius=12 * SCALE / 2))
    over(img, rgb(0x000000), np.asarray(shadow_img, dtype=np.float32) / 255.0 * 0.40)

    t = np.clip((ys - y0) / BODY, 0.0, 1.0)[..., None]
    over(img, BG_TOP * (1.0 - t) + BG_BOTTOM * t, body)

    inset = 1.0 * SCALE
    outer = coverage(sdf_rounded_rect(xs, ys, x0, y0, x1, y1, float(RADIUS)))
    inner = coverage(
        sdf_rounded_rect(xs, ys, x0 + inset, y0 + inset, x1 - inset, y1 - inset, float(RADIUS) - inset)
    )
    over(img, BORDER, np.clip(outer - inner, 0.0, 1.0))

    track_left = ORIGIN + 96 * SCALE
    track_right = ORIGIN + BODY - 96 * SCALE
    track_h = 118 * SCALE
    gap = 28 * SCALE
    first_top = ORIGIN + 188 * SCALE
    radius = 18 * SCALE
    span = track_right - track_left

    tracks = [
        (first_top, [(0.00, 0.86, CLIP), (0.90, 1.00, CLIP_DIM)]),
        (first_top + track_h + gap, [(0.00, 0.26, CLIP_DIM), (0.32, 0.84, CLIP), (0.88, 1.00, CLIP_DIM)]),
        (first_top + 2 * (track_h + gap), [(0.04, 0.82, CLIP), (0.86, 1.00, CLIP_DIM)]),
    ]
    for top, clips in tracks:
        fill_round_rect(img, xs, ys, (track_left, top, track_right, top + track_h), radius, TRACK, body)
        pad = 18 * SCALE
        for start, end, colour in clips:
            fill_round_rect(
                img,
                xs,
                ys,
                (
                    track_left + start * span + 14 * SCALE,
                    top + pad,
                    track_left + end * span - 14 * SCALE,
                    top + track_h - pad,
                ),
                12 * SCALE,
                colour,
                body,
            )

    # Crimson playhead cutting the tracks, with a downward cap at the top.
    head_x = ORIGIN + BODY * 0.57
    line_w = 44 * SCALE
    line_top = first_top - 36 * SCALE
    line_bot = first_top + 3 * track_h + 2 * gap + 22 * SCALE
    # Dark cut so the playhead reads as slicing the clips, even at 16 px.
    fill_round_rect(
        img,
        xs,
        ys,
        (head_x - line_w / 2 - 10 * SCALE, line_top + 52 * SCALE, head_x + line_w / 2 + 10 * SCALE, line_bot),
        10 * SCALE,
        BG_BOTTOM,
        body,
    )
    fill_round_rect(
        img,
        xs,
        ys,
        (head_x - line_w / 2, line_top + 56 * SCALE, head_x + line_w / 2, line_bot),
        10 * SCALE,
        PLAYHEAD,
        body,
    )

    cap_w = 118 * SCALE
    cap_h = 92 * SCALE
    cap_top = line_top - 8 * SCALE
    rel_x = xs - head_x
    rel_y = ys - cap_top
    half = cap_w / 2
    shoulder = cap_h * 0.46
    tri_t = np.clip((rel_y - shoulder) / (cap_h - shoulder), 0.0, 1.0)
    tri_half = half * (1.0 - tri_t)
    cap_half = np.where(rel_y < shoulder, half, tri_half)
    cap_sdf = np.maximum(np.abs(rel_x) - cap_half, np.maximum(-rel_y, rel_y - cap_h))
    over(img, PLAYHEAD_DEEP * 0.15 + PLAYHEAD * 0.85, coverage(cap_sdf) * body)

    out = np.clip(img * 255.0, 0, 255).astype(np.uint8)
    hi = Image.fromarray(out, mode="RGBA")
    return hi.resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def main() -> None:
    icon = draw_icon()
    dest = pathlib.Path(__file__).resolve().parent / "AppIcon.png"
    icon.save(dest, format="PNG")
    artifacts = pathlib.Path("/opt/cursor/artifacts")
    if artifacts.is_dir() or artifacts.parent.is_dir():
        artifacts.mkdir(parents=True, exist_ok=True)
        icon.save(artifacts / "AppIcon.png", format="PNG")
    print(f"wrote {dest} ({icon.size[0]}×{icon.size[1]} {icon.mode})")


if __name__ == "__main__":
    main()
