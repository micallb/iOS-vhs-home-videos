# Homegrain

An iPhone camcorder for home movies on VHS-C, Hi8, MiniDV and a 2009 pocket camera.
Sibling of Spindle (micallb/iOS-tape-player), built the same way:

* `project.yml` (XcodeGen), SwiftUI, iOS 17+, Swift 5 mode.
* CI (`.github/workflows/build.yml`) builds an unsigned IPA and publishes a release with a
  SideStore source: `https://github.com/micallb/iOS-vhs-home-videos/releases/latest/download/source.json`.
  A failed build uploads `errors.txt` to the `ci-log` release.
* Artwork: prompts in `ASSETS.md`; import a zip with `python3 scripts/import_skin.py <zip>`.
  Everything is drawn without an image and gets better with one.
