"""Generates the experience icon and the detail-page thumbnails for Higanbana Battlegrounds.

Run: python tools/make_store_art.py  (needs Pillow and a Roblox install for the game fonts).
Inputs:  assets/store/src/*.jpg and assets/wilds/*.jpg  (Studio captures, no HUD)
Outputs: assets/store/icon.png              512x512
         assets/store/thumb_1_shore.png     1920x1080 each, capture + title
         assets/store/thumb_2_elder.png
         assets/store/thumb_3_gods.png
         assets/store/thumb_4_builds.png
Every caption describes something that is in the game (see src/shared/Manual.luau).
"""

import glob
import os
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets" / "store" / "src"
WILDS = ROOT / "assets" / "wilds"
OUT = ROOT / "assets" / "store"

W, H = 1920, 1080
CREAM = (255, 240, 226)
LILY = (232, 40, 64)
INK = (24, 6, 12)


def roblox_font(name):
    pattern = os.path.expandvars(r"%LOCALAPPDATA%\Roblox\Versions\*\content\fonts\\") + name
    hits = sorted(glob.glob(pattern))
    if not hits:
        raise SystemExit(f"font {name} not found (needs a Roblox install)")
    return hits[-1]


BANGERS = roblox_font("Bangers-Regular.ttf")
BODY = roblox_font("Merriweather-Regular.ttf")


def grade(img):
    """Lifts the dusk haze a little so the reds read at thumbnail size."""
    img = ImageEnhance.Contrast(img).enhance(1.18)
    img = ImageEnhance.Color(img).enhance(1.22)
    return ImageEnhance.Sharpness(img).enhance(1.3)


def cover(img, w, h, focus=(0.5, 0.5)):
    """Scales to fill w x h and crops around the focus point (fractions of the image)."""
    scale = max(w / img.width, h / img.height)
    img = img.resize((round(img.width * scale), round(img.height * scale)), Image.LANCZOS)
    x = min(max(0, int(img.width * focus[0] - w / 2)), img.width - w)
    y = min(max(0, int(img.height * focus[1] - h / 2)), img.height - h)
    return img.crop((x, y, x + w, y + h))


def shade(img, top=0.0, bottom=0.75, start=0.5):
    """Darkens the lower part (and optionally the top) so the text always has contrast."""
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    h = img.height
    for y in range(h):
        t = y / h
        a = 0.0
        if t > start:
            a = bottom * ((t - start) / (1 - start)) ** 1.4
        if top and t < 0.25:
            a = max(a, top * (1 - t / 0.25))
        d.line([(0, y), (img.width, y)], fill=INK + (int(a * 255),))
    return Image.alpha_composite(img.convert("RGBA"), layer)


def outlined(img, xy, text, font, fill, stroke, width, anchor="ls", shadow=True):
    d = ImageDraw.Draw(img)
    if shadow:
        glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(glow).text(
            (xy[0] + 6, xy[1] + 8), text, font=font, fill=(0, 0, 0, 170), anchor=anchor,
            stroke_width=width, stroke_fill=(0, 0, 0, 170),
        )
        img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(8)))
        d = ImageDraw.Draw(img)
    d.text(xy, text, font=font, fill=fill, anchor=anchor, stroke_width=width, stroke_fill=stroke)


def lily_bar(img, x, y, length):
    d = ImageDraw.Draw(img)
    d.rectangle([x, y, x + length, y + 8], fill=LILY + (255,))


def thumb(src, out, title, sub, focus=(0.5, 0.5)):
    img = cover(grade(Image.open(src).convert("RGB")), W, H, focus)
    img = shade(img)
    outlined(img, (96, 900), title, ImageFont.truetype(BANGERS, 132), CREAM, LILY, 4)
    lily_bar(img, 100, 928, 220)
    outlined(img, (98, 1000), sub, ImageFont.truetype(BODY, 44), CREAM, INK, 3, shadow=False)
    img.convert("RGB").save(OUT / out, optimize=True)
    print("wrote", out)


def icon():
    src = Image.open(SRC / "elder.jpg").convert("RGB")
    # the Elder tree fills the middle of the capture; a square around it
    img = grade(src.crop((410, 20, 1110, 720))).resize((512, 512), Image.LANCZOS)
    img = shade(img, bottom=0.85, start=0.45)
    outlined(img, (256, 452), "HIGANBANA", ImageFont.truetype(BANGERS, 92), CREAM, LILY, 4, anchor="ms")
    outlined(img, (256, 494), "BATTLEGROUNDS", ImageFont.truetype(BANGERS, 40), CREAM, INK, 3, anchor="ms")
    img.convert("RGB").save(OUT / "icon.png", optimize=True)
    print("wrote icon.png")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    icon()
    thumb(SRC / "torii.jpg", "thumb_1_shore.png", "HIGANBANA BATTLEGROUNDS",
          "Fight among the red spider lilies of the Far Shore", focus=(0.5, 0.4))
    thumb(SRC / "elder.jpg", "thumb_2_elder.png", "THE THIRSTING ELDER",
          "Fell the world boss before it drinks its fill", focus=(0.5, 0.45))
    thumb(WILDS / "wardens.jpg", "thumb_3_gods.png", "THE PATH OF THE SIX GODS",
          "Six god islands, their wardens and the Rift beyond", focus=(0.5, 0.45))
    thumb(SRC / "wide.jpg", "thumb_4_builds.png", "25 BUILDS. 2-MINUTE RANKED ROUNDS.",
          "Pair any Tao with any weapon and climb the boards", focus=(0.5, 0.5))


if __name__ == "__main__":
    main()
