# Homegrain

An iPhone camcorder for home movies on VHS-C, Hi8, MiniDV and a 2009 pocket camera.
Sibling of Spindle (micallb/iOS-tape-player), built the same way:

* `project.yml` (XcodeGen), SwiftUI, iOS 17+, Swift 5 mode.
* CI (`.github/workflows/build.yml`) builds an unsigned IPA and publishes a release with a
  SideStore source: `https://github.com/micallb/iOS-vhs-home-videos/releases/latest/download/source.json`.
  A failed build uploads `errors.txt` to the `ci-log` release.
* Artwork: prompts in `ASSETS.md`; import a zip with `python3 scripts/import_skin.py <zip>`.
  Everything is drawn without an image and gets better with one.

## Finding your way

* `App/Sources/Camera`: the capture session and `Camcorder`, the state of the machine.
* `App/Sources/Recorder`: the original is written as shot; `Relook` bakes a look into a copy.
* `App/Sources/Model`: tapes, clips and `TapeLibrary` (two JSON files beside the videos). An
  entry that can't be read is skipped, never fatal; new fields must be optional.
* `App/Sources/Export`: everything that leaves the app, and its progress sheet.
* `App/Sources/Views`: `Camcorder`, `Library` (Recents and Tapes), `Playback`, `TV`.
* `App/Tests`: library and old-file fixtures, exports read back from real files, and
  pictures of every screen at four sizes. CI runs the three suites beside the device build
  and keeps the pictures as the `Homegrain-screens` artifact. A release needs all of them.

The last rework, what's still unproven and what to check on a phone: `docs/REWORK.md`.
