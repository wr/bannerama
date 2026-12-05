# Bannerama

A banner maker for the Mac, iPhone and iPad, in the spirit of the banner programs of the 1980s. Type one line
straight onto the paper, put a picture at each end, and print it as a long strip.

See it at [bannerama.wells.ee](https://bannerama.wells.ee/).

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

For the Mac App Store, build it without Sparkle, the updater, because the store updates the app:

```bash
BANNERAMA_APPSTORE=1 Tools/bundle.sh
```

That app is signed with the app sandbox, which the store requires: the system shuts it out of
everything not asked for in `Tools/AppStore.entitlements`. The signature is only good for
trying the app on this Mac. To sign with a certificate, name it in `BANNERAMA_SIGN_IDENTITY`.

To make the package the store takes, give it the two store certificates from the login keychain
and the provisioning profile, the file from Apple that ties the app to the developer account
(a "Mac App Store Connect" profile for `ee.wells.bannerama`, downloaded from Apple's developer
site):

```bash
BANNERAMA_APPSTORE=1 BANNERAMA_SIGN_IDENTITY="Apple Distribution" BANNERAMA_PROFILE=path/to/profile.provisionprofile BANNERAMA_INSTALLER_IDENTITY="3rd Party Mac Developer Installer" Tools/bundle.sh
```

That puts the profile inside the app, signs it, and wraps it in `.build/Bannerama.pkg`, signed
too. Add `BANNERAMA_VERSION` and `BANNERAMA_BUILD` for the version and build number, and
`BANNERAMA_UNIVERSAL=1` to build for Intel Macs as well. The store takes each build number only
once, so after an upload it turned away, send the next one with a higher `BANNERAMA_BUILD`.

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
pictures exported from the app. Some pages take their words from a Markdown file in the repo:
the privacy page at `/privacy/` is `PRIVACY.md`. `Tools/build_site.py` fills those in and
builds the whole site into `.build/site`. To look at it:

```bash
python3 Tools/build_site.py && python3 -m http.server -d .build/site
```

Then open http://localhost:8000. A change to `site/` or `PRIVACY.md` on `main` is built and
published by itself, by `.github/workflows/site.yml`.

## Fonts

The font menu leads with eleven bitmap fonts: Windy, Leman, Hudson, Riviera, Ransom, Attica,
Thames, Sunset and Lagoon, with Leman and Hudson in two sizes. Two picture fonts, Nile and
Bayou, appear as pictures for the banner's ends. Each is an homage to one of the fonts that
shipped with the Macintosh in 1984, drawn new a pixel at a time. No font data was copied
from Apple's. They are in `Fonts/homage.json`, copied from the project they are drawn in by
`Tools/update_fonts.py`.

The rest of the menu uses fonts that come with macOS.

## License

Copyright © 2026 Wells Riley.

Bannerama's code and its own pictures are licensed under [GPL-3.0-or-later](./LICENSE), with an
[additional permission](./LICENSE-APP-STORE.md) that allows copies to be distributed through
Apple's App Store. Contributions are taken on the same terms.

The bitmap fonts in [`Fonts/homage.json`](./Fonts/homage.json) are dedicated to the public domain under CC0 1.0. Their [own notice](./Fonts/HOMAGE-FONTS-LICENSE.md) says how they were made.
