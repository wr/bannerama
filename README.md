# Bannerama

A banner maker for the Mac, iPhone and iPad, in the spirit of the banner programs of the 1980s. Type one line
straight onto the paper, put a picture at each end, and print it as a long strip.

It is an early proof of concept. See it at [bannerama.wells.ee](https://bannerama.wells.ee/).

## Download

**[Download Bannerama for Mac](https://github.com/wr/bannerama/releases/latest/download/Bannerama.dmg)**

Needs macOS 26, on Apple silicon or Intel. Open the disk image and drag Bannerama to Applications.
It keeps itself up to date. Every version is on the
[releases page](https://github.com/wr/bannerama/releases).

## What it prints on

Pick a printer in the toolbar and the paper on screen follows it:

- **Continuous fanfold**, such as an Apple ImageWriter II set up with a long custom page: one
  strip, centered on whole sheets.
- **Roll paper**, such as a receipt printer: one strip, shrunk to the roll's width.
- **Cut sheets**, on any other printer: sideways pages to trim and tape end to end.

A banner can be in color, or in black and white, where each color becomes its own black
pattern and prints crisply on a one-color printer.

## Build and run

**Mac.** Needs macOS 26 and Swift 6.

```bash
swift run Bannerama
```

That runs it with a plain icon. For a real app with its icon, build `.build/Bannerama.app`:

```bash
Tools/bundle.sh
```

The icon is `Icon/Bannerama.icon`, which opens in Apple's Icon Composer. The iPhone and iPad app
uses the same one.

**iPhone and iPad.** Needs iOS 26, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
Make the Xcode project, open it, and run the Bannerama scheme.

```bash
xcodegen
```

```bash
open Bannerama.xcodeproj
```

On an iPhone or iPad you choose the paper in the Print sheet, because the printer is only chosen
in the system's print screen. When it prints, the banner is fitted to the paper that printer
holds. Printing as one strip on continuous or roll paper has not been tried on a real printer yet.

The drawing, the paper and most of the window are shared: they are in `Sources/Bannerama`. The
Mac's own window is `Sources/Bannerama/App.swift`, and the iPhone and iPad's is in `iOS`.

## Cut a release

A release of the Mac app is `Bannerama.dmg`: a disk image holding the app, signed with a Developer ID
certificate and notarized (checked by Apple), so it opens on any Mac with macOS 26, Apple
silicon or Intel. It is published as a GitHub release, and copies of the app already out there
update themselves to it with [Sparkle](https://sparkle-project.org), the app's updater.

Set up once:

1. Put a "Developer ID Application" certificate in the login keychain.
2. Save notary credentials in the keychain under the name `AC_PASSWORD`, with
   `xcrun notarytool store-credentials AC_PASSWORD`.
3. Have the Sparkle signing key in the login keychain. It signs each DMG, and the app refuses
   an update without that signature. Its public half is in `Tools/bundle.sh`.
4. Run `brew install create-dmg gh`, then `gh auth login`.

Then write the release's notes in `CHANGELOG.md`, under a `## v0.1` heading for its version.
With that merged, on a `main` that matches GitHub, give the script the version number:

```bash
Tools/release.sh 0.1
```

It builds, signs, notarizes and staples the app, wraps it in the DMG, does the same for the
DMG, and checks that Gatekeeper accepts both. It takes a few minutes, mostly waiting for
Apple. Then it publishes: it makes the GitHub release `v0.1` with the DMG attached, and adds it
to `appcast.xml` on the `gh-pages` branch, the list of releases the app reads to find a newer
one.

To try the script without sending anything to Apple or publishing anything, add
`--no-notarize`. That DMG is only for testing: other Macs will refuse it.

Only a release build has the updater turned on. `swift run` and a plain `Tools/bundle.sh` build
never check for updates.

## The web page

The page at [bannerama.wells.ee](https://bannerama.wells.ee/) is in `site/`. Its banners are
pictures exported from the app. A change to `site/` on `main` is published by itself, by
`.github/workflows/site.yml`.

## Fonts

The font menu leads with the classic Mac bitmap fonts: Chicago, Geneva, New York, Monaco,
San Francisco, Athens, London, Los Angeles and Venice. The Cairo and Mobile picture fonts
appear as pictures for the banner's ends. They are in `Fonts/apple.json`, decoded from the
fonts that shipped with Apple's System 6.0.8 and Mac OS 8.1. Those fonts are Apple's, not
part of this project's own work.

The rest of the menu uses fonts that come with macOS.

## License

Copyright © 2026 Wells Riley.

Bannerama's code and its own pictures are licensed under [GPL-3.0-or-later](./LICENSE).

The fonts in [`Fonts/apple.json`](./Fonts/apple.json) belong to Apple and are not covered by that license. Apple keeps all rights to them, and no license to them is granted here.
