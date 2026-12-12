# Building Bannerama

How to build and run the Mac, iPhone and iPad apps. To publish a version, see
[releasing.md](releasing.md).

## Mac

Needs macOS 26 and Swift 6.

```bash
swift run Bannerama
```

That runs it with a plain icon. For a real app with its icon, build `.build/Bannerama.app`:

```bash
Tools/bundle.sh
```

The icon is `Icon/Bannerama.icon`, which opens in Apple's Icon Composer. The iPhone and iPad app
uses the same one.

## Mac App Store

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
`BANNERAMA_UNIVERSAL=1` to build for Intel Macs as well. For TestFlight, the thumbnail
extension inside the app needs a profile of its own too, for `ee.wells.bannerama.thumbnail`:
name it in `BANNERAMA_THUMBNAIL_PROFILE`. The store takes each build number only
once, so after an upload it turned away, send the next one with a higher `BANNERAMA_BUILD`.

## iPhone and iPad

Needs iOS 26, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
Make the Xcode project, open it, and run the Bannerama scheme.

```bash
xcodegen
```

```bash
open Bannerama.xcodeproj
```

On iPhone and iPad, choose the paper in Bannerama’s Print sheet, then select a printer in the
system print dialog. Bannerama fits the banner to the printer’s paper. For Bluetooth receipt
printers, choose the printer directly in Bannerama’s Print sheet.

## Where the code is

The drawing, the paper and most of the window are shared: they are in `Sources/Bannerama`. The
Mac's own window is `Sources/Bannerama/App.swift`, and the iPhone and iPad's is in `iOS`.

`Thumbnail` is a small extension that draws each `.bannerama` file's icon in Finder and Files:
the picture of the banner saved inside the file. Without it they show a blank page. Both apps
carry it: `Tools/bundle.sh` builds it into the Mac app, and the `BanneramaThumbnail` target into
the iPhone and iPad app. A Mac shows the icons once a copy of the app with it inside has been
opened. `swift run` does not build it.

## Fonts

The font menu leads with eleven bitmap fonts: Windy, Leman, Hudson, Riviera, Ransom, Attica,
Thames, Sunset and Lagoon, with Leman and Hudson in two sizes. Two picture fonts, Nile and
Bayou, appear as pictures for the banner's ends. Each is an homage to one of the fonts that
shipped with the Macintosh in 1984, drawn new a pixel at a time. No font data was copied
from Apple's. They are in `Fonts/homage.json`, copied from the project they are drawn in by
`Tools/update_fonts.py`.

The rest of the menu uses fonts that come with macOS.
