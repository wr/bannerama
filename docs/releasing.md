# Releasing Bannerama

How to publish a new version of the Mac app, and the web page. To build the app, see
[building.md](building.md).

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
the privacy page at `/privacy/` is `PRIVACY.md`, and what's new at `/changes/` is
`CHANGELOG.md`. The picture link previews show is `.github/social-preview.png`.
`Tools/build_site.py` puts those in and builds the whole site into `.build/site`. To look at it:

```bash
python3 Tools/build_site.py && python3 -m http.server -d .build/site
```

Then open http://localhost:8000. A change to any of those on `main` is built and published by
itself, by `.github/workflows/site.yml`. A release's notes in `CHANGELOG.md` reach the page the
same way.
