"""Generate the MoTranslate app icon (ICO + PNG).

Draws a blue rounded square with a white translation glyph (⇄) and saves:
  - pdf2zh_next/assets/icon.ico   (multi-size: 16..256, for the exe)
  - pdf2zh_next/assets/icon.png   (256px, favicon / misc)

Usage:  python script/generate_icon.py
Requires: Pillow
"""
from __future__ import annotations

import pathlib
from PIL import Image, ImageDraw, ImageFont

SIZE = 256
RADIUS = 56
GRADIENT_TOP = (94, 158, 255)     # #5E9EFF
GRADIENT_BOTTOM = (22, 93, 230)   # #165DE6 (app primary-ish)
FONT_CANDIDATES = [
    "C:/Windows/Fonts/seguiisym.ttf",   # Segoe UI Symbol (has ⇄)
    "C:/Windows/Fonts/segoeui.ttf",     # Segoe UI
    "C:/Windows/Fonts/arialbd.ttf",     # Arial Bold
    "C:/Windows/Fonts/msyhbd.ttc",      # Microsoft YaHei Bold (fallback: 文)
]
GLYPH = "⇄"
FALLBACK_GLYPH = "文"  # if no font supports ⇄
FONT_SIZE = 148
ASSETS = pathlib.Path(__file__).resolve().parent.parent / "pdf2zh_next" / "assets"


def _find_font() -> tuple[ImageFont.FreeTypeFont, str]:
    for path in FONT_CANDIDATES:
        try:
            font = ImageFont.truetype(path, FONT_SIZE)
            # crude check: glyph width > 0
            probe = Image.new("RGBA", (SIZE, SIZE))
            d = ImageDraw.Draw(probe)
            bbox = d.textbbox((0, 0), GLYPH, font=font)
            if bbox[2] > bbox[0]:
                return font, GLYPH
        except OSError:
            continue
    # fallback: any CJK font with 文
    for path in FONT_CANDIDATES:
        try:
            font = ImageFont.truetype(path, FONT_SIZE)
            return font, FALLBACK_GLYPH
        except OSError:
            continue
    raise RuntimeError("no usable font found")


def _lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def make_icon() -> Image.Image:
    # 1) vertical gradient background
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    for y in range(SIZE):
        color = _lerp(GRADIENT_TOP, GRADIENT_BOTTOM, y / (SIZE - 1)) + (255,)
        ImageDraw.Draw(img).line([(0, y), (SIZE, y)], fill=color)

    # 2) rounded-square mask
    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, SIZE - 1, SIZE - 1], radius=RADIUS, fill=255
    )
    img.putalpha(mask)

    # 3) glyph with a soft shadow
    font, glyph = _find_font()
    draw = ImageDraw.Draw(img)
    bbox = draw.textbbox((0, 0), glyph, font=font)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    x = (SIZE - w) / 2 - bbox[0]
    y = (SIZE - h) / 2 - bbox[1]
    draw.text((x + 4, y + 5), glyph, font=font, fill=(0, 0, 0, 80))
    draw.text((x, y), glyph, font=font, fill=(255, 255, 255, 255))
    return img


def main() -> None:
    ASSETS.mkdir(parents=True, exist_ok=True)
    icon = make_icon()

    png_path = ASSETS / "icon.png"
    icon.save(png_path, format="PNG")
    print("saved", png_path)

    ico_path = ASSETS / "icon.ico"
    icon.save(
        ico_path,
        format="ICO",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    print("saved", ico_path)


if __name__ == "__main__":
    main()
