# Homegrain photoreal asset pack: prompts for ChatGPT

Homegrain draws every part itself, so it works with no images at all. Each image below
**replaces** one drawn surface. The parts that move or light up (the live picture, keys,
REC lamp, tape counter, cassette labels and handwriting, the TV tube) stay live, so the
images only supply materials and shells. That keeps it photoreal without becoming a dead
screenshot.

## How to deliver

1. Generate each image with ChatGPT using the prompts below. Where a prompt says
   **Attach guide**, upload that file from [`docs/asset-guides/`](docs/asset-guides) with the prompt.
2. Save each result with the **exact filename** in the heading (PNG or JPG are both fine).
3. Zip them and send me the zip, either in chat or committed as `skin-src/assets.zip`.
   I run `python3 scripts/import_skin.py skin-src/assets.zip`, which keys out the magenta,
   crops, resizes and lines everything up.

You don't need all of them. Anything you skip keeps the drawn version.
**Priority order:** `app_icon`, `body_vhsc`, `shell_vhsc_0`, `backdrop`, `tv_body`,
`deck_face`, `shelf_plank`, `shelf_back`, then the rest.

---

## Paste this first (style lock)

Start a fresh ChatGPT chat and paste this once, before the individual prompts, so every
image shares the same camera, light and level of realism:

> For every image in this conversation: real product photography of late-1980s to
> 2000s consumer video equipment, shot by a professional studio photographer.
> **Perfectly orthographic, straight-on view**, with the camera exactly perpendicular to the
> surface: no perspective, no tilt, no visible sides. Lighting is one large soft key light
> from the **upper left** plus a faint fill: soft, even and physically accurate. Materials
> must look real, not CGI. Plastic has a faint injection-mould texture, tiny sink marks
> and slightly rounded edges; metal has genuine brushed grain and microscopic scratches.
> Add a few believable imperfections (a speck of dust, a faint fingerprint, light edge wear)
> but keep the object clean and desirable. **No text, numbers, logos, brand names or
> symbols anywhere** unless I ask. No hands, no props, no reflections of a room or camera,
> no depth-of-field blur, no vignette, no drop shadow. Wherever I say "magenta", use flat,
> perfectly uniform pure magenta **#FF00FF** with no gradient, noise or shadow. Avoid the
> glossy, over-smooth "AI render" look. Aim for something you could mistake for a scan of
> the real object.

---

## Camcorder bodies (the surface each machine is moulded from)

The app draws the body's outline, the LCD, the keys and the switches; these images are the
**material** it's made of. Portrait 1024×1536, one prompt per file:

> Seamless, perfectly flat, face-on photo of **[MATERIAL]**, the outer shell of a
> [YEAR] [KIND]. Soft key light from the upper left, subtle large-scale tonal variation and
> a few microscopic signs of use. **No buttons, holes, edges, seams, screws, text or logos.**
> The surface fills the entire frame edge to edge.

| File | Year · kind | Material |
|---|---|---|
| `body_vhsc.png` | 1990 compact VHS-C palm camcorder | charcoal-black ABS plastic with a fine sand-blasted stipple, very slightly satin |
| `body_hi8.png` | 1995 Hi8 palm camcorder | near-black plastic with a faint warm undertone and a fine pebbled grip texture |
| `body_minidv.png` | 2002 MiniDV camcorder | gunmetal-silver painted magnesium with a fine metallic flake |
| `body_pocket.png` | 2009 pocket video camera | glossy piano-black plastic, soft wide reflections only |
| `body_charcoal.png` | (fallback for all) | dark charcoal rubberised plastic, soft-touch matte |

---

## Cassettes

The app draws the paper label and your handwriting on top, and keeps the shell's windows
from the photo. Each shell must match its guide exactly so the label lands in the right place.

### `shell_vhsc_0.png`: VHS-C cassette, face on
**Attach guide:** `guide_shell_vhsc.png` · landscape 1536×1024

> Using the attached template for exact proportions and positions, photograph the **front face
> of a compact VHS-C video cassette** in **solid black plastic**, seen perfectly face-on.
> Match the outer rounded rectangle exactly. The outlined white rectangle is the **label
> recess: plain, flat, slightly lower plastic, with no label on it**. The rounded blue outline
> is a **small smoked-clear window** showing the dark wound tape and the white take-up hub
> inside. Moulded grip ridges along the bottom edge, a tiny record-protect tab, a subtle
> mould parting line. Everything outside the cassette is **solid magenta #FF00FF**. No text,
> no logos, no format marks. Fill the frame like the template.

Same prompt and framing, changing only the plastic:

| File | Plastic |
|---|---|
| `shell_vhsc_1.png` | dark graphite grey |
| `shell_vhsc_2.png` | smoky translucent grey, the inner mechanism faintly visible |
| `shell_vhsc_3.png` | off-white, slightly warm |

### `shell_hi8_0.png`: 8 mm / Hi8 cassette, face on
**Attach guide:** `guide_shell_hi8.png` · landscape 1536×1024

> Using the attached template for exact proportions and positions, photograph the **front face
> of an 8 mm (Hi8) video cassette** in **solid black plastic**, perfectly face-on. The outlined
> white rectangle is the **label recess, plain and empty**. The rounded blue outline is the
> **wide smoked-clear window** showing both reels of dark metal-evaporated tape and two
> white hubs. Fine ribbing at the top edge, a tiny slide-tab. Everything outside the cassette
> is **solid magenta #FF00FF**. No text, no logos, no format marks.

| File | Plastic |
|---|---|
| `shell_hi8_1.png` | charcoal grey |
| `shell_hi8_2.png` | metallic silver-grey |
| `shell_hi8_3.png` | champagne gold |

### `shell_minidv_0.png`: MiniDV cassette, face on
**Attach guide:** `guide_shell_minidv.png` · landscape 1536×1024

> Using the attached template for exact proportions and positions, photograph the **front face
> of a MiniDV cassette** in **silver-grey plastic**, perfectly face-on. The outlined white
> rectangle is the **label recess, plain and empty**. The rounded blue outline is the **small
> clear window** showing both tiny reels of tape. Crisp modern moulding, a sliding record-tab.
> Everything outside the cassette is **solid magenta #FF00FF**. No text, no logos, no
> format marks.

| File | Plastic |
|---|---|
| `shell_minidv_1.png` | translucent deep blue |
| `shell_minidv_2.png` | solid black |
| `shell_minidv_3.png` | glossy white |

---

## The room

### `backdrop.png`: what the camcorder sits on
Portrait 1024×1536

> Top-down photo of a **1990s living-room coffee table in dark walnut veneer**, soft
> directional light from the upper left, fine natural grain and a satin finish with a
> couple of faint ring marks. Moody, warm and low-key. Nothing on the table. Fills the frame.

### `shelf_back.png`: the back of the tape shelf
Portrait 1024×1536

> Straight-on photo of the **back panel of a wooden media cabinet**: dark stained oak
> veneer in soft shadow, a little darker toward the bottom. No objects, no edges. Fills the frame.

### `shelf_plank.png`: one shelf plank, front edge
Wide 1600×120 (or 1536×1024, I'll crop)

> Straight-on photo of the **front edge of a solid oak shelf plank**: warm honey-brown oiled
> wood, long horizontal grain, slightly softened edges with honest wear. The plank fills the
> entire frame edge to edge. No brackets, no background.

### `tv_body.png`: the television's cabinet surface
Landscape 1536×1024

> Seamless, perfectly flat, face-on photo of the **moulded plastic cabinet of a 1990s
> 20-inch CRT television**: dark charcoal-grey textured plastic with a faint fine stipple.
> **No screen, buttons, speaker holes, edges, text or logos.** Fills the frame edge to edge.

### `deck_face.png`: the video deck's front panel surface
Wide 1600×500 (or 1536×1024, I'll crop)

> Seamless, perfectly flat, face-on photo of the **brushed aluminium front panel of a 1990s
> video cassette deck**: silver, fine horizontal brushing, satin anodised finish.
> **No slot, buttons, display, edges, text or logos.** Fills the frame edge to edge.

---

## App icon

> A **square 1024×1024 iOS app icon**, opaque, square corners (iOS rounds them), no text,
> no logos, no brand names, no badges. Real studio product photography of one object,
> centred, filling about 80% of the frame, lit by one large soft light from the upper left
> with a soft contact shadow under it. The object must read clearly at 60 pixels: strong
> silhouette, simple background. Photoreal materials, not a 3D render.

| File | Icon |
|---|---|
| `app_icon.png` | A compact black 1990 VHS-C palm camcorder seen from its left side, big lens toward the viewer's left, the red REC lamp glowing, on warm dark brown. Debadged. |

### Alternate icons (Settings › App icon)

The app ships with drawn versions; any of them can be replaced the same way:

| File | Icon |
|---|---|
| `app_icon_hi8.png` | A near-black 1995 Hi8 palm camcorder from the side, REC lamp lit, on deep teal. Debadged. |
| `app_icon_silver.png` | A gunmetal-silver 2002 MiniDV camcorder from the side, on deep navy. Debadged. |
| `app_icon_pocket.png` | A glossy white 2009 pocket video camera standing upright, small screen on top, big red record button, on raspberry pink. Debadged. |
| `app_icon_tape.png` | A black VHS-C cassette with a cream paper label scrawled in blue felt-tip, on a walnut table. |
