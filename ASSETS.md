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
**Priority order:** the camcorders (`face_<id>` + `keys_<id>`, see below; start with the
machines you love), then `app_icon`, `body_vhsc`, `shell_vhsc_0`, `backdrop`, `tv_body`,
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

## Camcorders: the real machines, photographed (replaces the drawn camcorder)

Twelve machines, each modelled on a legendary real camcorder. In the camera bag (MENU) you
pick one, and it then works the way the real one did: its own keys, its zoom rocker, its
fader, night mode on the late-'90s Sonys, and a black-and-white tube viewfinder on the
early machines. Every machine gets **two images**:

* `face_<id>.png` shows the machine **as the operator sees it while shooting**, with the
  **screen** and the **key panel** painted magenta. The app keys out the magenta, runs the
  live picture behind the screen hole and puts working keys behind the panel hole, so the
  real bezel overlaps both just as it does on the machine.
* `keys_<id>.png` shows that machine's keys on their own, **laid out exactly as they sit
  inside the magenta panel**. The app cuts each key out and makes it press.

Until both exist, the app keeps its drawn camcorder in that machine's colours, with the same
keys, so nothing is lost. A face on its own also works: drawn keys then sit in the panel.
The face is used with the phone held upright; turned sideways, the drawn camcorder takes over.

**Attach one or two real photos** of the machine to each request (an eBay or museum photo of
the back or the LCD side). Without a reference, ChatGPT invents the controls.

Brand names and logos are removed: Homegrain copies each machine's shape, materials, colours
and layout but not its badges. Functional markings stay (START/STOP, W/T, FADER, DATE, ▲
EJECT, ▶, battery and jack symbols).

### Paste this first (once, in a fresh chat)

> I'm making a camcorder app that shows real vintage camcorders, photographed. For each
> machine I name, make two images, one per message, and wait for me to say "next" before
> moving on.
>
> **Image 1, the face (`face_<id>.png`).** Portrait **1024×1536**. A museum-quality studio
> product photograph of a mint original of the machine, as it was sold, seen **from the
> operator's position while shooting**. Use my attached photo as the reference for shape,
> proportions, colours, materials and every control, and match it 1:1 rather than
> reinterpreting it.
> * **The screen faces the lens squarely, with no tilt, and sits in the upper half of the
>   frame, as large as the machine allows.**
>   * If the machine has a **flip-out LCD**, show the panel swung open with its screen facing
>     us, and the body beside and below it.
>   * If it has a **built-in screen** (slab or pocket cameras), show it from straight behind.
>   * If it has **only an eyepiece viewfinder**, show it from straight behind, close up, so
>     the viewfinder's rubber eyecup is big in the upper half, with the back of the body
>     (battery, thumb START/STOP button) below it.
> * **Screen:** fill everything you'd see on the screen, or through the eyepiece glass, with
>   flat #FF00FF, keeping the real bezel or eyecup rim around it. No reflections on it.
> * **Key panel:** remove the machine's main buttons (I list them below) and replace the
>   area where they sit with **one flat #FF00FF panel**, keeping the body around it. It must
>   sit **below the screen** and be clearly separate from it. On camcorders make it a wide
>   strip, about 4 to 5 times wider than tall, where the button row is. On pocket cameras
>   make it the rounded area that holds the button cluster. **Make the panel big: at least
>   half the machine's width.** These keys get pressed with a thumb on a phone, so scale the
>   button area up if the real one is small, the way a product close-up would.
> * The whole machine is in frame, filling about 90% of it. Real materials, not CGI:
>   textured ABS plastic, rubber grip, satin paint, real screws, slightly raised printed
>   legends, a speck of dust. Soft studio light from the upper left. No hands, no strap
>   dangling into the frame, no props, no reflections of a room.
> * **Background: flat, uniform pure magenta #FF00FF** right up to the outline, with no
>   shadow, gradient or floor.
> * **Remove every brand name, logo, model number and trademark** (e.g. Handycam, Palmcorder,
>   NightShot, Flip, Kodak, Sony, JVC, Panasonic, Canon, Sharp). Show plain surface where they
>   were and don't replace them with other text. Keep functional markings.
> * Magenta appears nowhere else on the machine.
>
> **Image 2, the keys (`keys_<id>.png`).** The same machine's keys only, photographed straight
> on, unpressed, in their real shape, colour, material and legend style, **arranged exactly as
> they will sit inside the magenta panel of Image 1** (same proportions as that panel).
> Exactly the keys I list, no more and no fewer:
> * On camcorders, **one row, left to right, in my order**.
> * On pocket cameras, **in the real cluster arrangement** (described in my list).
> * If the real machine has a slider or rocker for one of them, show it as a key with that
>   legend in the machine's own style. The zoom rocker becomes **two keys, W and T**.
> * Each key stands alone with a clear **#FF00FF gap** around it. Background pure #FF00FF,
>   no shadows, and the keys fill the frame.
>
> Say which machine you're on, and after each image tell me anything you weren't sure about.

### Then, one machine at a time

Send `<machine> — keys: <list> — attach photo — id <id>` and save the two results under the
names shown. The key list must be exactly as written here: the app maps each key by its position.

| id | Real machine | Keys, in order | Notes for ChatGPT |
|---|---|---|---|
| `shoulder84` | JVC GR-C1 (1984) | START/STOP, W, T, DATE, EJECT ▲, MENU | the silver-grey shoulder VHS-C with the side eyepiece viewfinder; eyepiece view from behind |
| `palm91` | Panasonic Palmcorder, early '90s (e.g. PV-41) | START/STOP, W, T, FADER, DATE, EJECT ▲, MENU | black palm-size VHS-C, eyepiece viewfinder |
| `compact93` | JVC GR-AX compact VHS-C (early '90s, e.g. GR-AX75) | START/STOP, W, T, FADER, EJECT ▲, MENU | dark grey palm VHS-C, eyepiece viewfinder |
| `passport89` | Sony CCD-TR55 "Passport" 8 mm Handycam (1989) | START/STOP, W, T, DATE, EJECT ▲, MENU | the tiny black passport-size one, eyepiece viewfinder |
| `bigview92` | Sharp ViewCam (1992–93, e.g. VL-HL100) | START/STOP, W, T, SELF, DATE, EJECT ▲, MENU | slab body with the big LCD on its back and the swivelling lens; show the back straight on |
| `vision99` | Sony CCD-TRV Hi8 Handycam with NightShot (late '90s, e.g. CCD-TRV65) | START/STOP, W, T, NIGHT, FADER, DATE, EJECT ▲, MENU | silver-grey, flip-out LCD open; the NightShot switch is labelled just NIGHT |
| `vx95` | Sony DCR-VX1000 (1995) | START/STOP, W, T, FADER, DATE, EJECT ▲, MENU | the black three-chip MiniDV; colour eyepiece viewfinder from behind |
| `upright99` | Sony DCR-PC100 (1999) | START/STOP, W, T, NIGHT, DATE, EJECT ▲, MENU | silver upright MiniDV, flip-out LCD open |
| `indie02` | Panasonic AG-DVX100 (2002) | START/STOP, W, T, FADER, DATE, EJECT ▲, MENU | black prosumer MiniDV, flip-out LCD open |
| `ultra07` | Flip Video Ultra (2007) | **+** (top), then ▶, big red ● record, trash (middle row), then **−** (below), then a small round MENU key (lowest) | white body, screen on top, the button cross below |
| `mino08` | Flip Mino (2008) | same as `ultra07` | glossy black slim body, touch-style buttons shown as keys |
| `zi09` | Kodak Zi8 (2009) | same as `ultra07` | raspberry-red pocket camera |

Optional: `body_<id>.png` (the bodies section below) replaces the drawn body's material for
one machine only, and is used when its face is missing or the phone is sideways.

---

## The television and the video deck (photographed, replaces the drawn TV and deck)

Same system as the camcorders: a face with magenta holes, and its keys on their own.

| File | What |
|---|---|
| `face_tv.png` | The whole TV, front on. **Screen glass = magenta** (the app plays the tape behind it). **Power button = a small magenta patch** below the screen. Landscape 1536×1024. |
| `keys_tv.png` | Just that TV's power button, on magenta. Landscape 1536×1024. |
| `face_deck.png` | The whole VCR front, straight on. **Display window = magenta** (upper right; the app lights PLAY and the counter in it). **Transport key row = one wide magenta strip** below it, **at least 60% of the deck's width**, so the keys are big enough to press on a phone. Leave the cassette flap as it is. Landscape 1536×1024. |
| `keys_deck.png` | That VCR's six transport keys in one row, left to right: **REW ◀◀, PLAY ▶, PAUSE ❚❚, FF ▶▶, STOP ■, EJECT ▲**, magenta gaps between. Landscape 1536×1024. |

> Museum-quality studio product photograph of a mint **[late-1980s 20-inch CRT colour
> television in black plastic with a curved glass tube and a speaker grille below the
> screen / mid-1990s silver front-loading VHS video deck]**, perfectly orthographic and
> straight on, filling about 90% of the frame. Real materials: textured plastic, brushed
> aluminium, raised printed legends, a speck of dust. Soft studio light from the upper left.
> **Background: flat pure magenta #FF00FF**, with no shadow or floor. [Holes as listed for
> this file.] The holes are flat #FF00FF with the real bezel around them. **No brand names,
> logos or model numbers anywhere** (plain surface instead); keep functional markings.

## Cassettes on the shelf (photographed spines and packs)

| File | What |
|---|---|
| `spine_vhsc_0.png` … `_3` | One VHS-C cassette in its clear case, seen **spine-on**, standing upright (tall and narrow, about 1 : 3.5), with **the spine label area magenta** (the app writes the label there). Shells 0–3 match the cassette shells: black, graphite grey, smoky translucent grey, off-white. |
| `spine_hi8_0.png` … `_3` | The same for an 8 mm / Hi8 cassette case (about 1 : 4). Shells: black, charcoal, metallic silver-grey, champagne gold. |
| `spine_minidv_0.png` … `_3` | The same for a MiniDV case (about 1 : 3.8). Shells: silver, translucent deep blue, black, glossy white. |
| `pack_vhsc.png`, `pack_hi8.png`, `pack_minidv.png` | A shrink-wrapped retail **3-pack of blank tapes**, front on, period packaging design, with **the tape-length number area painted magenta** (the app prints 30/60/90 there). Portrait. |

> Studio product photograph, perfectly straight on, of [the object]. Real plastic, real
> shrink-wrap with soft highlights, printed card with a little ink texture. **Background flat
> pure magenta #FF00FF**, no shadow. [Magenta area as listed.] **No brand names or logos**:
> invent nothing in their place, but generic words like "HIGH GRADE", "VIDEO CASSETTE",
> "SP/LP" and the format name are fine.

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
