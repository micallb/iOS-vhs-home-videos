#!/usr/bin/env python3
"""Turn the ChatGPT-generated images into app-ready skin files.

    python3 scripts/import_skin.py path/to/assets.zip   (or a folder)

* Files are matched by name (see ASSETS.md), e.g. shell_vhsc_0.png, body_hi8.png.
* Pure magenta (#FF00FF) backgrounds are keyed out to transparency with soft,
  de-spilled edges, then the object is cropped and resized to the exact proportions
  the app draws it at, so imperfect AI framing still lines up.
* face_<machine>.png / keys_<machine>.png (see ASSETS.md, "Camcorders"): the machine's
  screen and key slot are painted magenta too; those holes are measured and written to
  face_<machine>.json, and each key in the strip to keys_<machine>.json, so the app can put
  the live picture and working keys exactly behind them.
* Output goes to App/Resources/Skin/ (JPG for opaque surfaces, PNG/WebP with alpha otherwise).
"""
import io
import json
import os
import re
import sys
import zipfile

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "App", "Resources", "Skin")

# name -> (size, mode)   mode: opaque | cutout | holed | gloss (light on black, made see-through)
# Cassette sizes keep each format's real proportions (see CassetteStyle.aspect).
SPECS = {
    r"backdrop": ((1200, 1800), "opaque"),
    r"body_(charcoal|vhsc|hi8|minidv|pocket|shoulder84|palm91|compact93|passport89|bigview92|vision99|vx95|upright99|indie02|ultra07|mino08|zi09)": ((1000, 1500), "opaque"),
    r"shell_vhsc_[0-3]": ((920, 590), "cutout"),
    r"shell_hi8_[0-3]": ((950, 625), "cutout"),
    r"shell_minidv_[0-3]": ((660, 480), "cutout"),
    r"shelf_back": ((1200, 1800), "opaque"),
    r"shelf_plank": ((1600, 120), "opaque"),
    r"shelf_walnut": ((1600, 200), "opaque"),
    r"shelf_bay": ((1200, 640), "opaque"),
    r"bench": ((1200, 1800), "opaque"),
    r"wall_paint": ((1200, 1800), "opaque"),
    r"case_gloss": ((940, 610), "gloss"),
    r"label_holder": ((660, 200), "holed"),
    r"tv_body": ((1200, 1000), "opaque"),
    r"deck_face": ((1600, 500), "opaque"),
    # Cut out, with one magenta hole the app fills: the spine's label, the pack's length band.
    # Sizes keep the proportions the shelf draws them at (CassetteSpine.size, BlankPack).
    r"spine_vhsc_[0-3]": ((240, 833), "holed"),
    r"spine_hi8_[0-3]": ((220, 897), "holed"),
    r"spine_minidv_[0-3]": ((200, 764), "holed"),
    r"pack_vhsc": ((704, 800), "holed"),
    r"pack_hi8": ((604, 800), "holed"),
    r"pack_minidv": ((648, 800), "holed"),
}

# How many keys each machine's strip has, left to right (Machine.controls in the app).
MACHINE_KEYS = {
    "shoulder84": 6, "palm91": 7, "compact93": 6,
    "passport89": 6, "bigview92": 7, "vision99": 8,
    "vx95": 7, "upright99": 7, "indie02": 7,
    "ultra07": 6, "mino08": 6, "zi09": 6,
    # The television (its power key) and the video deck (REW, PLAY, PAUSE, FF, STOP, EJECT).
    "tv": 1, "deck": 6,
}

ICON_SETS = os.path.join(ROOT, "App", "Resources", "Assets.xcassets")


def key_magenta(img):
    """RGBA with magenta removed; edge pixels get partial alpha and spill removed."""
    a = np.asarray(img.convert("RGB")).astype(np.float32) / 255
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    m = np.clip((np.minimum(r, b) - g - 0.25) / 0.35, 0, 1)
    alpha = 1 - m
    spill = np.clip(np.minimum(r, b) - g, 0, 1) * (1 - alpha * 0.6)
    out = np.dstack([np.clip(r - spill * 0.8, 0, 1), g, np.clip(b - spill * 0.8, 0, 1), alpha])
    rgba = Image.fromarray((out * 255).astype(np.uint8), "RGBA")
    rgba.putalpha(rgba.getchannel("A").filter(ImageFilter.MinFilter(3)))
    return rgba


def crop_to_content(rgba):
    bbox = rgba.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()
    return rgba.crop(bbox) if bbox else rgba


def cover(img, size):
    img = img.convert("RGB")
    sw, sh = img.size
    k = max(size[0] / sw, size[1] / sh)
    img = img.resize((max(1, round(sw * k)), max(1, round(sh * k))), Image.LANCZOS)
    x, y = (img.width - size[0]) // 2, (img.height - size[1]) // 2
    return img.crop((x, y, x + size[0], y + size[1]))


def _components(mask):
    from scipy import ndimage
    lab, _ = ndimage.label(mask)
    out = []
    for i, sl in enumerate(ndimage.find_objects(lab), start=1):
        if sl is None:
            continue
        ys, xs = sl
        out.append({"id": i, "x": xs.start, "y": ys.start, "w": xs.stop - xs.start, "h": ys.stop - ys.start,
                    "area": int((lab[sl] == i).sum()),
                    "touches": xs.start == 0 or ys.start == 0 or xs.stop == mask.shape[1] or ys.stop == mask.shape[0]})
    return out, lab


def _fit_long(rgba, longest):
    k = longest / max(rgba.size)
    if k < 1:
        rgba = rgba.resize((round(rgba.width * k), round(rgba.height * k)), Image.LANCZOS)
    return rgba


def process_face(img, longest=1800):
    """A camcorder seen from the operator's side, on magenta, with its screen (LCD or the
    eyepiece glass) and its key slot also painted magenta. Returns (rgba, layout)."""
    from scipy import ndimage
    rgba = _fit_long(crop_to_content(key_magenta(img)), longest)
    a = np.asarray(rgba.getchannel("A"))
    W, H = rgba.size
    comps, lab = _components(a < 128)
    holes = [c for c in comps if not c["touches"] and c["area"] > W * H * 0.0008]
    for c in holes:
        c["aspect"] = c["w"] / max(c["h"], 1)
    # The two biggest openings: the upper one is the screen, the lower one the key panel.
    big = sorted(holes, key=lambda c: -c["area"])[:2]
    if not big:
        raise ValueError("no screen found: paint the LCD or eyepiece glass magenta (#FF00FF)")
    big.sort(key=lambda c: c["y"] + c["h"] / 2)
    screen = big[0]
    keys = big[1] if len(big) > 1 else None

    # Anything else that came out see-through (specks, a strap loop) is filled dark.
    px = np.asarray(rgba).copy()
    for c in comps:
        if c is screen or c is keys or c["touches"]:
            continue
        m = ndimage.binary_dilation(lab == c["id"], iterations=2) & (px[..., 3] < 250)
        px[m, 0] = px[m, 1] = px[m, 2] = 16
        px[m, 3] = 255
    rgba = Image.fromarray(px, "RGBA")

    def norm(c):
        return [round(c["x"] / W, 5), round(c["y"] / H, 5), round(c["w"] / W, 5), round(c["h"] / H, 5)]

    layout = {"size": [W, H], "screen": norm(screen)}
    if keys is not None:
        layout["keys"] = norm(keys)
        # The colour of the moulding around the key panel: the app fills the gaps between
        # the keys with it, a shade deeper, so the panel reads as recessed into the body.
        ring = ndimage.binary_dilation(lab == keys["id"], iterations=14) & ~ndimage.binary_dilation(lab == keys["id"], iterations=4)
        ring &= px[..., 3] > 250
        if ring.any():
            layout["panel"] = [int(v) for v in np.median(px[ring][:, :3], axis=0)]
    return rgba, layout


def ring_colour(px, lab, hole_id):
    """Median colour of the surface just around a hole."""
    from scipy import ndimage
    m = lab == hole_id
    ring = ndimage.binary_dilation(m, iterations=14) & ~ndimage.binary_dilation(m, iterations=4) & (px[..., 3] > 250)
    return [int(v) for v in np.median(px[ring][:, :3], axis=0)] if ring.any() else None


def process_holed(img, size):
    """A cut-out object resized to `size`, with its biggest enclosed magenta hole measured.
    Returns (rgba, layout)."""
    rgba = crop_to_content(key_magenta(img)).resize(size, Image.LANCZOS)
    a = np.asarray(rgba.getchannel("A"))
    W, H = rgba.size
    comps, lab = _components(a < 128)
    holes = [c for c in comps if not c["touches"] and c["area"] > W * H * 0.004]
    if not holes:
        raise ValueError("no magenta area found inside the object")
    h = max(holes, key=lambda c: c["area"])
    layout = {"size": [W, H], "hole": [round(h["x"] / W, 5), round(h["y"] / H, 5), round(h["w"] / W, 5), round(h["h"] / H, 5)]}
    c = ring_colour(np.asarray(rgba), lab, h["id"])
    if c:
        layout["panel"] = c
    return rgba, layout


def process_keys(img, count, longest=1600):
    """The machine's keys on magenta, laid out as they sit on the machine, with magenta gaps
    between them. Returns the image and each key's rectangle in reading order."""
    from scipy import ndimage
    rgba = _fit_long(crop_to_content(key_magenta(img)), longest)
    a = np.asarray(rgba.getchannel("A"))
    solid = ndimage.binary_closing(a > 128, iterations=2)
    comps, _ = _components(solid)
    comps = sorted(comps, key=lambda c: -c["area"])
    if comps:
        comps = [c for c in comps if c["area"] > comps[0]["area"] * 0.02]
    if len(comps) != count:
        raise ValueError(f"found {len(comps)} keys, expected {count} separate keys")
    # Reading order: rows top to bottom (keys whose centres are within half a key height
    # share a row), then left to right.
    comps.sort(key=lambda c: c["y"] + c["h"] / 2)
    half = sorted(c["h"] for c in comps)[len(comps) // 2] / 2
    rows, row = [], []
    for c in comps:
        if row and (c["y"] + c["h"] / 2) - (row[0]["y"] + row[0]["h"] / 2) > half:
            rows.append(row)
            row = []
        row.append(c)
    rows.append(row)
    comps = [c for r in rows for c in sorted(r, key=lambda c: c["x"])]
    W, H = rgba.size
    rects = [[round(c["x"] / W, 5), round(c["y"] / H, 5), round(c["w"] / W, 5), round(c["h"] / H, 5)] for c in comps]
    return rgba, {"size": [W, H], "keys": rects}


def save_machine(stem, data):
    """face_<id> or keys_<id>; returns an error message, or None when imported."""
    kind, mid = stem.split("_", 1)
    if mid not in MACHINE_KEYS:
        return f"{stem}: no machine called {mid}"
    img = Image.open(io.BytesIO(data))
    try:
        out, layout = process_face(img) if kind == "face" else process_keys(img, MACHINE_KEYS[mid])
    except ValueError as e:
        return f"{stem}: {e}"
    for old in (".png", ".jpg", ".webp", ".json"):
        p = os.path.join(OUT, stem + old)
        if os.path.exists(p):
            os.remove(p)
    out.save(os.path.join(OUT, stem + ".webp"), quality=88, method=6)
    with open(os.path.join(OUT, stem + ".json"), "w") as fh:
        json.dump(layout, fh)
    return None


def iter_inputs(src):
    if os.path.isdir(src):
        for dp, _, fs in os.walk(src):
            for f in fs:
                with open(os.path.join(dp, f), "rb") as fh:
                    yield f, fh.read()
    else:
        with zipfile.ZipFile(src) as z:
            for n in z.namelist():
                if not n.endswith("/") and "__MACOSX" not in n:
                    yield os.path.basename(n), z.read(n)


def save_icon(stem, data):
    icon = Image.open(io.BytesIO(data)).convert("RGB").resize((1024, 1024), Image.LANCZOS)
    if stem == "app_icon":
        icon.save(os.path.join(ICON_SETS, "AppIcon.appiconset", "icon-1024.png"))
        icon.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, "docs", "icon.png"))
        icon.resize((240, 240), Image.LANCZOS).save(os.path.join(OUT, "icon_classic.png"))
        return True
    name = stem[len("app_icon_"):]
    if not re.fullmatch(r"[a-z0-9]+", name):
        return False
    d = os.path.join(ICON_SETS, f"AppIcon-{name.capitalize()}.appiconset")
    if not os.path.isdir(d):
        # A new alternate icon: its own set, and a place in the build's list.
        os.makedirs(d)
        with open(os.path.join(d, "Contents.json"), "w") as f:
            json.dump({"images": [{"filename": "icon-1024.png", "idiom": "universal",
                                   "platform": "ios", "size": "1024x1024"}],
                       "info": {"author": "xcode", "version": 1}}, f, indent=2)
    icon.save(os.path.join(d, "icon-1024.png"))
    icon.resize((240, 240), Image.LANCZOS).save(os.path.join(OUT, f"icon_{name}.png"))
    register_alternate_icons()
    return True


def register_alternate_icons():
    """Lists every AppIcon-* set in project.yml, so each becomes a Home Screen choice."""
    names = sorted(n[:-len(".appiconset")] for n in os.listdir(ICON_SETS)
                   if n.startswith("AppIcon-") and n.endswith(".appiconset"))
    path = os.path.join(ROOT, "project.yml")
    with open(path) as f:
        text = f.read()
    line = 'ASSETCATALOG_COMPILER_ALTERNATE_APP_ICON_NAMES: "' + " ".join(names) + '"'
    text = re.sub(r'ASSETCATALOG_COMPILER_ALTERNATE_APP_ICON_NAMES: "[^"]*"', line, text)
    with open(path, "w") as f:
        f.write(text)


def main(src):
    os.makedirs(OUT, exist_ok=True)
    done, skipped, failed = [], [], []
    for name, data in iter_inputs(src):
        stem, ext = os.path.splitext(name.lower())
        if ext not in (".png", ".jpg", ".jpeg", ".webp"):
            continue
        stem = stem.replace("-", "_").replace(" ", "_")
        if stem == "app_icon" or stem.startswith("app_icon_"):
            (done if save_icon(stem, data) else skipped).append(stem)
            continue
        if re.fullmatch(r"(face|keys)_[a-z0-9]+", stem):
            err = save_machine(stem, data)
            if err:
                failed.append(err)
            else:
                done.append(stem)
            continue
        match = next((spec for pat, spec in SPECS.items() if re.fullmatch(pat, stem)), None)
        if not match:
            skipped.append(name)
            continue
        size, mode = match
        for old in (".png", ".jpg", ".webp"):
            p = os.path.join(OUT, stem + old)
            if os.path.exists(p):
                os.remove(p)
        img = Image.open(io.BytesIO(data))
        if mode == "holed":
            try:
                out, layout = process_holed(img, size)
            except ValueError as e:
                failed.append(f"{stem}: {e}")
                continue
            for old_ext in (".png", ".jpg", ".webp", ".json"):
                if os.path.exists(os.path.join(OUT, stem + old_ext)):
                    os.remove(os.path.join(OUT, stem + old_ext))
            out.save(os.path.join(OUT, stem + ".webp"), quality=88, method=6)
            with open(os.path.join(OUT, stem + ".json"), "w") as fh:
                json.dump(layout, fh)
            done.append(stem)
            continue
        if mode == "gloss":
            light = np.asarray(cover(img, size).convert("L")).astype(np.float32)
            light = np.clip((light - 10) / 245, 0, 1) * 255  # a photographed black is never quite 0
            out = np.full((size[1], size[0], 4), 255, np.uint8)
            out[..., 3] = light.astype(np.uint8)
            Image.fromarray(out, "RGBA").save(os.path.join(OUT, stem + ".webp"), quality=88, method=6)
        elif mode == "opaque":
            cover(img, size).save(os.path.join(OUT, stem + ".jpg"), quality=86, optimize=True, progressive=True)
        else:
            crop_to_content(key_magenta(img)).resize(size, Image.LANCZOS).save(os.path.join(OUT, stem + ".png"), optimize=True)
        done.append(stem)
    print("imported:", ", ".join(sorted(done)) or "nothing")
    if skipped:
        print("ignored (name not recognised):", ", ".join(skipped))
    for f in failed:
        print("NOT imported:", f)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
