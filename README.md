# NotchPal

A free, open source app that puts the MacBook notch to work.

- **Arrange windows.** Drag a window up to the notch and drop it on a layout: halves, thirds, quarters, centered, full screen, or back to its previous size. An outline shows where it will land.
- **Control music.** Album cover, title, position and playback buttons for whatever is playing, including Spotify, Apple Music and browser tabs.
- **Handle files.** Drop files on the notch to park them there. Then drag them out somewhere else, copy and paste, copy or move them to a folder, AirDrop them, or convert them.

NotchPal does not show the time, calendar, battery or anything else the menu bar already does. Music, files and window layouts can each be turned off, and so can its menu bar icon.

On macOS 26 and later the open notch is Liquid Glass. Earlier versions get a blurred material.

Music and files each have their own tab, so the notch shows one thing at a time. It opens on the tab you used last, and switches to Files by itself when you drag a file in.

## Requirements

A MacBook with a notch (any MacBook Air or Pro that has one) and macOS 14 or later. The notch is measured from the screen, so every size and display scaling works. "Scale to fit below built-in camera" hides the notch and must be off.

## Build

```bash
xcode-select --install
```

```bash
scripts/build-app.sh && open build/NotchPal.app
```

Liquid Glass needs Xcode 26 or later to build; older versions build the blurred material only.

Running the tests (`swift test`) needs the full Xcode. `Tests/UI` drives the finished app with real mouse events and takes screenshots; it takes over the machine, so it only runs in CI. To try the app on a Mac without a notch, start it with a simulated one:

```bash
open --env NOTCHPAL_SIMULATE_NOTCH=1 build/NotchPal.app
```

Apps downloaded from CI or a release are not notarized, so macOS blocks them the first time. Allow NotchPal in System Settings › Privacy & Security › Open Anyway.

## Use

| To | Do this |
| --- | --- |
| Open the notch | Rest the pointer on it, or click it |
| Switch between music and files | Click a tab to the left of the notch |
| Arrange a window | Drag it by the title bar up into the notch, then drop it on a layout |
| Add files | Drag them to the notch, or open it and press Paste |
| Act on some files only | Click them (⌘-click for several); with no selection, buttons act on all |
| Take a file off the shelf | Point at it and click the ×; the file itself stays where it is |
| Turn features on or off | Use the menu bar icon, or Settings |
| Open Settings | Use the menu bar icon or the gear in the notch, or open NotchPal again |

### Permissions

- **Accessibility** is needed to move other apps' windows. Nothing else uses it. Builds signed ad hoc, the default, lose this permission on every rebuild: remove NotchPal from the list in System Settings and add it again, or sign with your own certificate using `SIGN_IDENTITY="Apple Development: …" scripts/build-app.sh`.
- **Automation** is asked for only if Pages, Numbers or Keynote is used for a conversion.

### macOS window gestures

Pushing a window against the very top of the screen can also trigger macOS's own tiling or Mission Control. If they get in the way, turn off the options for dragging windows to the menu bar or the top of the screen in System Settings › Desktop & Dock.

## Conversions

| From | To |
| --- | --- |
| PNG, JPEG, HEIC, TIFF, GIF, WebP, AVIF, BMP, PSD | PNG, JPEG, HEIC, TIFF, GIF, PDF |
| PDF | PNG or JPEG (one per page), plain text |
| Word, RTF, OpenDocument, HTML, Markdown, plain text | PDF, Word, RTF, OpenDocument, HTML, plain text |
| PowerPoint, Excel, OpenDocument, Pages, Numbers, Keynote | PDF, with a suitable app installed |
| MP3, M4A, WAV, AIFF, FLAC, CAF | M4A, WAV, AIFF, FLAC |
| MP4, MOV | MP4, MOV, M4A |

Results are saved next to the original. Originals are never changed and existing files are never overwritten.

Word to PDF is as good as the app doing it. NotchPal uses LibreOffice if it is installed, then Pages. With neither, it falls back to the text engine in macOS, which leaves out images, headers and footers, and it tells you so. Animated GIFs convert as their first frame. Markdown is treated as plain text.

## Privacy and security

- NotchPal makes no network connections and collects nothing. What is playing and what is on the shelf stay on your Mac.
- Files are converted in a separate process that has no network access and can write only to temporary folders; NotchPal then puts the result next to the original. A damaged or malicious file can make a conversion fail, not take down the notch. Pages, Numbers and Keynote are the exception: they do the export themselves, under their own rules.
- LibreOffice is only started if it carries The Document Foundation's signature.
- Titles, times and covers reported by players and web pages are limited in size and checked before they are shown.

## How it works

`Sources/NotchPalCore` holds the logic that needs no Mac (geometry, layouts, decoding, conversion rules) and is covered by tests that also run on Linux. `Sources/NotchPal` is the app.

macOS has no public API for reading what other apps are playing. NotchPal uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), which relies on a private framework, so a macOS update could break the music controls until the adapter is updated.

## License

MIT. The bundled mediaremote-adapter is BSD 3-Clause.
