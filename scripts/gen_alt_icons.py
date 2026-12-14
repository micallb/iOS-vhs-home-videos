#!/usr/bin/env python3
"""Draw Homegrain's alternate app icons (picked in Settings › App icon).

Writes one AppIcon-<Name>.appiconset per icon into Assets.xcassets (1024x1024, opaque),
plus a 240 px preview per icon at App/Resources/Skin/icon_<name>.png, which Settings
shows. The default icon is previewed as icon_classic.png.

A ChatGPT image named app_icon_<name>.png given to import_skin.py replaces the drawn
one for that name (see ASSETS.md); don't re-run this script afterwards.
"""
import json
import os

from PIL import Image, ImageDraw, ImageFilter

from gen_icon import S, camcorder, paste_shape, vgrad

ROOT = os.path.join(os.path.dirname(__file__), "..")
SKIN = os.path.join(ROOT, "App", "Resources", "Skin")
XC = os.path.join(ROOT, "App", "Resources", "Assets.xcassets")


def pocket():
    """The 2009 pocket camera: a glossy slab, lens up top, big red record button."""
    img = vgrad(S, S, (232, 92, 120), (140, 30, 60))
    sh = Image.new("L", (S, S), 0)
    ImageDraw.Draw(sh).rounded_rectangle([S * 0.33, S * 0.16, S * 0.71, S * 0.92], 150, fill=190)
    img.paste((40, 0, 10), mask=sh.filter(ImageFilter.GaussianBlur(60)))
    paste_shape(img, vgrad(10, 200, (250, 250, 250), (200, 200, 206)), (S * 0.30, S * 0.12, S * 0.70, S * 0.88), 140)
    d = ImageDraw.Draw(img)
    # screen
    paste_shape(img, vgrad(10, 100, (30, 34, 40), (8, 8, 12)), (S * 0.36, S * 0.20, S * 0.64, S * 0.44), 30)
    d = ImageDraw.Draw(img)
    # record button
    d.ellipse([S * 0.43, S * 0.55, S * 0.57, S * 0.69], fill=(60, 60, 66))
    d.ellipse([S * 0.455, S * 0.575, S * 0.545, S * 0.665], fill=(225, 40, 36))
    # keys around it
    for (x, y) in ((0.5, 0.51), (0.5, 0.73), (0.39, 0.62), (0.61, 0.62)):
        d.ellipse([S * (x - 0.018), S * (y - 0.012), S * (x + 0.018), S * (y + 0.012)], fill=(150, 150, 158))
    # pop-out USB arm hint and gloss
    d.rounded_rectangle([S * 0.30, S * 0.80, S * 0.70, S * 0.82], 10, fill=(180, 180, 186))
    gloss = Image.new("L", (S, S), 0)
    ImageDraw.Draw(gloss).polygon([(S * 0.30, S * 0.12), (S * 0.56, S * 0.12), (S * 0.30, S * 0.5)], fill=60)
    img.paste((255, 255, 255), mask=gloss.filter(ImageFilter.GaussianBlur(40)))
    return img


def tape():
    """A VHS-C cassette with a handwritten label, on the walnut table."""
    img = vgrad(S, S, (96, 58, 34), (40, 22, 12))
    sh = Image.new("L", (S, S), 0)
    ImageDraw.Draw(sh).rounded_rectangle([S * 0.12, S * 0.30, S * 0.92, S * 0.82], 60, fill=200)
    img.paste((0, 0, 0), mask=sh.filter(ImageFilter.GaussianBlur(60)))
    x0, y0, x1, y1 = S * 0.09, S * 0.24, S * 0.91, S * 0.76
    paste_shape(img, vgrad(10, 200, (52, 52, 56), (18, 18, 20)), (x0, y0, x1, y1), 60)
    w, h = x1 - x0, y1 - y0
    paste_shape(img, vgrad(10, 100, (246, 240, 224), (232, 224, 204)),
                (x0 + w * 0.07, y0 + h * 0.08, x0 + w * 0.69, y0 + h * 0.64), 14)
    d = ImageDraw.Draw(img)
    for i in range(3):
        yy = y0 + h * (0.22 + i * 0.14)
        d.line([(x0 + w * 0.10, yy), (x0 + w * 0.66, yy)], fill=(160, 175, 210), width=5)
    # a pen scrawl on the label
    pts = []
    import math
    for k in range(60):
        t = k / 59
        pts.append((x0 + w * (0.12 + 0.48 * t), y0 + h * (0.30 + 0.035 * math.sin(t * 18) - 0.02 * t)))
    d.line(pts, fill=(24, 30, 80), width=16, joint="curve")
    # window with the reel
    wx0, wy0 = x0 + w * 0.74, y0 + h * 0.18
    paste_shape(img, vgrad(10, 100, (40, 34, 30), (10, 8, 8)), (wx0, wy0, wx0 + w * 0.19, wy0 + h * 0.36), 40)
    d = ImageDraw.Draw(img)
    cx, cy = wx0 + w * 0.095, wy0 + h * 0.18
    d.ellipse([cx - 70, cy - 70, cx + 70, cy + 70], fill=(70, 46, 30))
    d.ellipse([cx - 34, cy - 34, cx + 34, cy + 34], fill=(232, 230, 224))
    gloss = Image.new("L", (S, S), 0)
    ImageDraw.Draw(gloss).ellipse([-S * 0.3, -S * 0.75, S * 1.3, S * 0.44], fill=20)
    img.paste((255, 255, 255), mask=gloss.filter(ImageFilter.GaussianBlur(30)))
    return img


ICONS = {
    "Hi8": lambda: camcorder(bg_top=(18, 70, 74), bg_bottom=(4, 20, 24), glow_rgb=(30, 120, 120),
                             body_top=(52, 50, 48), body_bottom=(14, 13, 12)),
    "Silver": lambda: camcorder(bg_top=(26, 40, 86), bg_bottom=(6, 10, 26), glow_rgb=(50, 80, 150),
                                body_top=(176, 178, 186), body_bottom=(92, 94, 102), lens_rgb=(30, 40, 90)),
    "Pocket": pocket,
    "Tape": tape,
}


def write_set(name, img):
    d = os.path.join(XC, f"AppIcon-{name}.appiconset")
    os.makedirs(d, exist_ok=True)
    img.save(os.path.join(d, "icon-1024.png"), optimize=True)
    with open(os.path.join(d, "Contents.json"), "w") as fh:
        json.dump({"images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                   "info": {"author": "xcode", "version": 1}}, fh, indent=2)


def preview(name, img):
    os.makedirs(SKIN, exist_ok=True)
    img.resize((240, 240), Image.LANCZOS).save(os.path.join(SKIN, f"icon_{name.lower()}.png"), optimize=True)


def main():
    classic = Image.open(os.path.join(XC, "AppIcon.appiconset", "icon-1024.png")).convert("RGB")
    preview("Classic", classic)
    for name, build in ICONS.items():
        img = build().resize((1024, 1024), Image.LANCZOS).convert("RGB")
        write_set(name, img)
        preview(name, img)
        print("icon", name)


if __name__ == "__main__":
    main()
