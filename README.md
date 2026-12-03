# Bannerama

A banner maker for the Mac, in the spirit of the banner programs of the 1980s. Type one line
straight onto the paper, put a picture at each end, and print it as a long strip.

It is an early proof of concept.

## What it prints on

Pick a printer in the toolbar and the paper on screen follows it:

- **Continuous fanfold**, such as an Apple ImageWriter II set up with a long custom page: one
  strip, centred on whole sheets.
- **Roll paper**, such as a receipt printer: one strip, shrunk to the roll's width.
- **Cut sheets**, on any other printer: sideways pages to trim and tape end to end.

A banner can be in colour, or in black and white, where each colour becomes its own black
pattern and prints crisply on a one-colour printer.

## Build and run

Needs macOS 26 and Swift 6.

```bash
swift run Bannerama
```

That runs it with a plain icon. For a real app with its icon, build `.build/Bannerama.app`:

```bash
Tools/bundle.sh
```

The icon is `Icon/Bannerama.icon`, which opens in Apple's Icon Composer.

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
