#!/usr/bin/env python3
"""Draw the templates attached to the cassette-shell prompts in ASSETS.md: the outline
on magenta, with where the app puts the label marked, so the generated shells line up."""
import os

from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "docs", "asset-guides")

# Keep in step with CassetteStyle.aspect and CassetteFace.labelRect.
FORMATS = {
    "vhsc": (92 / 59, (0.07, 0.08, 0.62, 0.56), [(0.74, 0.18, 0.19, 0.36)]),
    "hi8": (95 / 62.5, (0.08, 0.52, 0.84, 0.38), [(0.2, 0.12, 0.6, 0.3)]),
    "minidv": (66 / 48, (0.08, 0.08, 0.84, 0.42), [(0.25, 0.58, 0.5, 0.26)]),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    W, H = 1536, 1024
    for name, (aspect, label, windows) in FORMATS.items():
        img = Image.new("RGB", (W, H), (255, 0, 255))
        d = ImageDraw.Draw(img)
        cw = int(W * 0.86)
        ch = int(cw / aspect)
        if ch > H * 0.86:
            ch = int(H * 0.86)
            cw = int(ch * aspect)
        x0, y0 = (W - cw) // 2, (H - ch) // 2
        d.rounded_rectangle([x0, y0, x0 + cw, y0 + ch], radius=int(cw * 0.03), fill=(70, 70, 74), outline=(20, 20, 20), width=6)
        lx, ly, lw, lh = label
        d.rectangle([x0 + lx * cw, y0 + ly * ch, x0 + (lx + lw) * cw, y0 + (ly + lh) * ch], outline=(255, 255, 255), width=5)
        for wx, wy, ww, wh in windows:
            d.rounded_rectangle([x0 + wx * cw, y0 + wy * ch, x0 + (wx + ww) * cw, y0 + (wy + wh) * ch],
                                radius=int(wh * ch * 0.25), outline=(120, 200, 255), width=5)
        img.save(os.path.join(OUT, f"guide_shell_{name}.png"))
        print("guide", name)


if __name__ == "__main__":
    main()
