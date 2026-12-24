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

## The premium set: six images for the bookcase and the cutting mat

Wanted next, best first. Each one is picked up on its own; until it's there the app draws or
borrows something in its place. The feeling to aim for: **made at home by someone very good
at it**. A bookcase built in the garage and oiled by hand, not one from a showroom and not
something rustic. Start a fresh chat, paste the **style lock** at the top of this file, then
ask for them one at a time.

### `shelf_walnut.png`: the front edge of a shelf
Wide 1536×1024 (I crop to a wide strip across the middle)

> The **front edge of a thick solid walnut shelf, planed and oiled by hand by a skilled home
> woodworker**, seen dead straight on, running perfectly level across the whole width of the
> frame and out of both sides. Deep brown walnut, real straight grain running left to right,
> the faintest ripple left by a hand plane, a soft hand-sanded top corner catching a thin line
> of warm light, one small tight knot, and a satin oil finish. **Fill the whole frame with the
> wood of that edge.** No gaps, screws, objects, text or background.

### `shelf_bay.png`: the inside of one bay of the bookcase
Landscape 1536×1024 (I crop to about 1.9:1)

> The **empty inside of one wide bay of a hand-built walnut bookcase**, seen dead straight on:
> only its back, made of a few wide vertical boards fitted closely side by side with fine
> shadow lines between them, each board's grain slightly different. Lit by a warm lamp
> somewhere to the upper left of the room: the top quarter falls into deep shadow under the
> shelf above, the middle and lower left are gently lit, and it darkens again at the right.
> Rich, dark and low in contrast, so pale cassettes stand out against it. **No shelf edges,
> sides, objects, text or lamps in view.**

### `wall_paint.png`: the wall the bookcase hangs on
Portrait 1024×1536

> Seamless, face-on photo of a **painted plaster wall in an ordinary family house**: deep, muted
> olive green, brushed on by hand, with very faint roller and brush texture and one or two
> barely visible touch-ups. Matte. Warm lamplight falls softly from the upper left and fades
> into darkness toward the bottom. Dark overall and quiet, because white controls sit on top.
> **No furniture, pictures, sockets, skirting, cracks or text.**

### `bench.png`: the cutting mat the editor lies on
Portrait 1024×1536

> Seamless, face-on photo of a **well-used, dark green self-healing craft cutting mat**, filling the
> frame. Very dark and even, with a thin, faint, perfectly straight printed grid of small
> squares, and a few hair-thin old cut marks that only just catch the light. Soft light from
> the top. Low contrast: it sits behind controls. **No numbers, letters, logos, rulers, tools,
> edges or objects.**

### `label_holder.png`: the brass holder on the shelf edge
Wide 1536×1024, holder centred and filling most of the width, about 3.3 times wider than tall

> A small **brass card-label holder** of the kind screwed to old library drawers, seen dead
> straight on: a slim rectangular brass frame, softly aged and polished by hands, with one tiny
> brass screw at each end, the two slots not quite lined up. **Everything inside the frame, where
> the card would sit, is flat pure magenta #FF00FF**, and that window takes up most of it.
> Background flat pure magenta #FF00FF too, with no shadow. No text.

### `case_gloss.png`: light on a clear plastic cassette case
Landscape 1536×1024

> Only the **reflections on the front of a clear, hard plastic video cassette case**, photographed
> straight on against **pure black (#000000)**: one soft, wide diagonal band of window light from
> the upper left, thin bright lines along the moulded edges of the case, which exactly reach
> the edges of the frame, and one or two hairline scuffs. Everything that isn't a reflection is
> pure black. No cassette, no label, no text, no colour.

---

### `mat_paper.webp`, `mat_abs.webp`: paper and moulded plastic
The index card and the finder's key deck. Square, about 1024, one even material with no
objects, edges or lighting gradient.

### `sample_1.webp` to `sample_4.webp`: the camera bag's sample pictures
Four 4:3 home-movie moments (mixing bowl, dog in the garden, paw on an armchair, toy bricks)
with **no look, date or faces**: the app lays each format's real look on them itself.

These six are already in the app and go straight into `App/Resources/Skin`.

---

## App icons (Settings › App icon)

Twelve Home Screen icons to choose from. Start a **fresh ChatGPT chat** for these (the
camcorder style lock above is for a different kind of shot), paste the style lock below
once, then ask for each icon by its line in the table, one image per message.

### Paste this first (icon style lock)

> For every image in this conversation: a **square 1024×1024 iOS app icon**. Fill the
> whole square edge to edge: opaque, **square corners** (iOS rounds them itself), no
> border, no frame, no rounded-rectangle tile drawn in. **No text, letters, numbers,
> logos, brand names or badges anywhere**, not even on the objects: every camcorder and
> cassette is debadged. One hero subject, big and bold: it fills 70–85% of the square,
> centred or slightly low, with a strong, simple silhouette that still reads at 60
> pixels. Real studio product photography, not a 3D render or an illustration: real
> plastic, rubber, glass and paper with fine wear, one large soft key light from the upper
> left, a soft rim light from behind, a gentle contact shadow. The background is a single
> rich colour with a soft radial falloff (lighter behind the subject, darker at the
> corners), never busy, never a gradient of two different hues. Slight warm film grain.
> Late-1980s to 2000s home video gear, photographed today with love.

### The icons

| File | Icon |
|---|---|
| `app_icon.png` | **Classic.** A compact black 1990 VHS-C palm camcorder in three-quarter view from the front left: the big round lens and its glass catching a soft highlight toward the viewer, the eyepiece tube sticking out at the back, the red REC lamp glowing, the hand strap on the far side. Warm chocolate-brown background. |
| `app_icon_hi8.png` | **Hi8.** A near-black mid-1990s Hi8 palm camcorder, three-quarter view from the front right, rounder and smaller than the VHS-C, its flip-out LCD screen opened toward the viewer and glowing with a soft warm picture of a sunset beach (no text on the screen). Deep teal background. |
| `app_icon_silver.png` | **Silver.** A gunmetal-silver early-2000s MiniDV camcorder standing upright, three-quarter view, the lens barrel toward the viewer's left with a small blue-violet reflection in its coating, the tape door seam visible on the side. Deep navy background. |
| `app_icon_pocket.png` | **Pocket.** A glossy white 2009 pocket video camera standing upright, front on and very slightly turned: a small glowing screen on the upper half, a big round red record button below it with a rocker ring around it, a tiny lens on the top edge. Raspberry-pink background. |
| `app_icon_shoulder.png` | **Shoulder.** A big 1984 shoulder-mount VHS camcorder in side view facing left, the long lens hood and the eyepiece on its arm, a red and orange stripe along the body, the foam shoulder pad underneath. Mustard-yellow background. |
| `app_icon_tape.png` | **Tape.** A black VHS-C cassette lying at a slight angle, seen from above at three-quarters, its cream paper label scrawled with a short wavy line in blue felt-tip (a squiggle, no letters), the clear window showing the dark tape on both reels. Walnut-brown background. |
| `app_icon_adapter.png` | **Adapter.** A black VHS-C cassette half slid into its full-size grey VHS adapter shell, the adapter's lid open, seen from above at three-quarters, the small cassette clearly smaller than the shell. Burnt-orange background. |
| `app_icon_viewfinder.png` | **Viewfinder.** Looking straight into a camcorder eyepiece: a black rubber eyecup ring filling most of the square, and in the middle a small glowing black-and-white picture of a child on a garden lawn, soft and slightly curved like a tiny tube, with a single red dot glowing in its top-left corner (no letters). Almost-black background. |
| `app_icon_eyecup.png` | **Eyecup.** A close macro photo of a camcorder's soft black rubber eyecup from the side, the eyepiece tube behind it, a tiny warm glow escaping from inside the cup. Dusty-blue background. |
| `app_icon_lens.png` | **Lens.** A camcorder lens seen straight on, filling the square: the black barrel ring, the glass with deep purple-green-amber coating reflections and a soft rainbow flare across it, the iris faintly visible inside. Black background. |
| `app_icon_tv.png` | **TV.** A small 1990s portable CRT television with a curved glass screen, front on, a VHS-C tape on top of it, the screen glowing tracking-error blue with two soft horizontal noise bands rolling through it. Warm-grey background. |
| `app_icon_night.png` | **Night.** The black 1990s palm camcorder from the Hi8 icon, three-quarter view, but the whole photo in night-vision green phosphor: glowing green highlights, deep green-black shadows, fine green grain, a small infrared lamp beside the lens glowing. Near-black green background. |

You don't need all twelve; anything you skip keeps its current icon (or isn't offered).
Any extra icon you'd like works too: name it `app_icon_<oneword>.png` and it becomes a
choice of its own.
