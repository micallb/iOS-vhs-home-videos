#!/usr/bin/env python3
"""Draw the Homegrain app icon (1024x1024, no alpha) with Pillow: a debadged
palm camcorder seen from the side, lens toward the viewer's left, REC lamp lit."""
import os

from PIL import Image, ImageDraw, ImageFilter

S = 2048  # supersample, downscaled at the end
ROOT = os.path.join(os.path.dirname(__file__), "..")


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def vgrad(w, h, top, bottom):
    img = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        d.line([(0, y), (w, y)], fill=lerp(top, bottom, y / max(h - 1, 1)))
    return img


def hgrad(w, h, left, right):
    return vgrad(h, w, left, right).rotate(90, expand=True).transpose(Image.FLIP_TOP_BOTTOM)


def paste_shape(img, fill_img, box, radius):
    x0, y0, x1, y1 = [int(v) for v in box]
    m = Image.new("L", (x1 - x0, y1 - y0), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, x1 - x0 - 1, y1 - y0 - 1], radius, fill=255)
    img.paste(fill_img.resize((x1 - x0, y1 - y0)), (x0, y0), m)


def camcorder(bg_top=(64, 38, 30), bg_bottom=(18, 10, 9), glow_rgb=(120, 64, 40),
              body_top=(78, 78, 84), body_bottom=(26, 26, 30), lens_rgb=(40, 52, 110)):
    """The whole icon as a 2048 px RGB image."""
    img = vgrad(S, S, bg_top, bg_bottom)
    # glow behind
    glow = Image.new("L", (S, S), 0)
    ImageDraw.Draw(glow).ellipse([S * 0.1, S * 0.05, S * 0.95, S * 0.8], fill=120)
    img = Image.composite(Image.new("RGB", (S, S), glow_rgb), img, glow.filter(ImageFilter.GaussianBlur(S * 0.13)))

    # contact shadow
    sh = Image.new("L", (S, S), 0)
    ImageDraw.Draw(sh).rounded_rectangle([S * 0.2, S * 0.36, S * 0.92, S * 0.78], 120, fill=200)
    img.paste((0, 0, 0), mask=sh.filter(ImageFilter.GaussianBlur(70)))

    # body
    bx0, by0, bx1, by1 = S * 0.30, S * 0.30, S * 0.90, S * 0.72
    paste_shape(img, vgrad(10, 200, body_top, body_bottom), (bx0, by0, bx1, by1), 110)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([bx0 + 6, by0 + 6, bx1 - 6, by1 - 6], 104, outline=(110, 110, 118), width=6)

    # tape door seam and window
    d.rounded_rectangle([S * 0.50, S * 0.47, S * 0.84, S * 0.66], 30, outline=(18, 18, 20), width=8)
    paste_shape(img, vgrad(10, 100, (40, 34, 30), (12, 10, 10)), (S * 0.58, S * 0.53, S * 0.76, S * 0.60), 24)
    d = ImageDraw.Draw(img)
    for cx in (S * 0.62, S * 0.72):
        d.ellipse([cx - 22, S * 0.565 - 22, cx + 22, S * 0.565 + 22], fill=(220, 216, 208))

    # top viewfinder / handle
    paste_shape(img, vgrad(10, 100, tuple(int(c * 0.9) for c in body_top), tuple(int(c * 1.1) for c in body_bottom)), (S * 0.46, S * 0.20, S * 0.86, S * 0.33), 60)
    d = ImageDraw.Draw(img)
    # eyecup at the back
    paste_shape(img, vgrad(10, 100, (36, 36, 38), (8, 8, 10)), (S * 0.84, S * 0.19, S * 0.93, S * 0.34), 40)

    # lens barrel
    paste_shape(img, hgrad(200, 10, (20, 20, 22), (70, 70, 76)), (S * 0.10, S * 0.36, S * 0.34, S * 0.64), 40)
    d = ImageDraw.Draw(img)
    for i in range(7):
        x = S * (0.15 + i * 0.022)
        d.line([(x, S * 0.37), (x, S * 0.63)], fill=(14, 14, 16), width=10)
    # front glass
    cx, cy, r = S * 0.10, S * 0.50, S * 0.14
    d.ellipse([cx - r * 0.42, cy - r, cx + r * 0.42, cy + r], fill=(10, 10, 14))
    g = Image.new("L", (S, S), 0)
    ImageDraw.Draw(g).ellipse([cx - r * 0.30, cy - r * 0.78, cx + r * 0.26, cy + r * 0.78], fill=255)
    lens = Image.new("RGB", (S, S), lens_rgb)
    img.paste(lens, (0, 0), g.filter(ImageFilter.GaussianBlur(10)))
    d = ImageDraw.Draw(img)
    d.ellipse([cx - r * 0.12, cy - r * 0.55, cx + r * 0.08, cy - r * 0.20], fill=(190, 200, 255))

    # REC lamp
    lx, ly = S * 0.40, S * 0.36
    halo = Image.new("L", (S, S), 0)
    ImageDraw.Draw(halo).ellipse([lx - 90, ly - 90, lx + 90, ly + 90], fill=170)
    img.paste((255, 40, 30), mask=halo.filter(ImageFilter.GaussianBlur(40)))
    d = ImageDraw.Draw(img)
    d.ellipse([lx - 34, ly - 34, lx + 34, ly + 34], fill=(255, 70, 50))
    d.ellipse([lx - 14, ly - 20, lx + 6, ly - 4], fill=(255, 210, 200))

    # hand strap
    paste_shape(img, vgrad(10, 100, (52, 40, 32), (22, 16, 14)), (S * 0.36, S * 0.66, S * 0.88, S * 0.76), 50)

    # top gloss
    gloss = Image.new("L", (S, S), 0)
    ImageDraw.Draw(gloss).ellipse([-S * 0.3, -S * 0.75, S * 1.3, S * 0.40], fill=22)
    img.paste((255, 255, 255), mask=gloss.filter(ImageFilter.GaussianBlur(30)))
    return img


def main():
    img = camcorder()
    out = img.resize((1024, 1024), Image.LANCZOS).convert("RGB")
    out.save(os.path.join(ROOT, "App", "Resources", "Assets.xcassets", "AppIcon.appiconset", "icon-1024.png"))
    os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)
    out.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "docs", "icon.png"))
    print("icon written")


if __name__ == "__main__":
    main()
