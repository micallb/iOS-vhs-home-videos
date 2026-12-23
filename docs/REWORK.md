# The December 2026 rework

## What changed

**Safer videos**
* The library reads entry by entry. One bad entry loses only itself; a damaged file is copied
  aside (`…-damaged-<time>.json`) before anything new is written.
* A take cut off by a crash or a dead battery is found on the next launch and put back with
  the date, look and format it was shot with.
* A failed take is never deleted if it holds any picture. Failed saves are shown.
* Calls, other apps taking the camera, heat and a full phone end a take cleanly. The picture's
  way up is held for the length of a take.
* Exports check for space first, show progress, can be stopped, and check the file plays
  before handing it over. An export that stalls gives up and says so.

**Three places: Camera, Recents, Tapes**
* Camera: pinch zoom, hold to keep focus, light, a slip after each take, the camera bag with a
  same-scene look comparison, and Pass the Camera.
* Recents: every video by day. Play, look, save, share, delete, or put on a tape.
* Tapes: search, order, shelf or list; index card with marked moments and where you left off;
  trim, split, reorder and undo, none of which touch the video.
* The tape editor is a strip of frames under a fixed playhead, with a trimmer that shows the
  whole take. Five more images are wanted for it and the bookcase: see "The premium set" in
  `ASSETS.md`.
* Watching: a plain picture first, the television one tap away.

## Data

Nothing is converted, and older files open as they are. New fields are all optional:

| Where | New |
|---|---|
| A scene in `tapes.json` / `clips.json` | `source` (which video a split scene came from), `moments` |
| Beside a video while it's being shot | a small `.take` note, used only to bring back a cut-off take |
| UserDefaults | `wound.<tape>`, tape order, list or shelf, television or plain |

An older build opens the new files too: it ignores the new fields, and would drop marked
moments the next time it saved.

## Artwork

Used from the handoff: `mat_paper`, `mat_abs` and the four `sample_` pictures. The repo's own
camcorders, keys, cassettes, television, deck and wood were kept: they fit these machines and
have working key and screen cut-outs, which the supplied generic hardware doesn't. The room
plates, detail crops and web fonts belong to the website and aren't in the app.

## Not in the app

* Bringing in videos from Photos or Files. The app never had it.
* Favourites, and a recently-deleted bin (deleting asks first and is final).
* Any cloud, account or sharing service of our own; sharing uses the iPhone's share sheet.

## Check on a phone

The tests run in a simulator, which has no camera, torch, calls or heat. None of this is proven
until it's been done on a real phone:

1. **Update over the current build.** Every tape, label, look and video is still there.
2. **Film on each format.** Sound in step, picture upright, plays back at once.
3. **Turn the phone during a take.** The picture stays the way up it started.
4. **Ring the phone during a take**, and open another camera app over it. The take is kept.
5. **Force-quit during a 30-second take**, then reopen. All but the last few seconds is back.
6. **Nearly fill the phone and film.** It stops, says so, and keeps the take.
7. **Pinch, W/T, hold-to-focus, LIGHT, SELF, NIGHT, FADER** on a machine that has each.
8. **Save a tape of several formats** to Photos, once with the app in front and once leaving it
   halfway (it should fail cleanly or finish, never hang). Check date order in Photos.
9. **Share one original** by AirDrop and compare it with the one in the app.
10. **Listen with the look on**, with headphones and through the speaker.
11. **VoiceOver and the largest text size** through Camera, Recents, Tapes and the editor.
12. **iPhone Duo**: folded, opened, and opened during a take.
13. **The tape editor by hand**: dragging and flicking the strip, holding a scene to move it,
    and both trim handles. The tests check the sums and the screens, not the feel.
14. **Twenty minutes of filming** in a warm room: frame rate, heat and battery.
