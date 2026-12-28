# NotchPal

A free, open source app that puts the MacBook notch to work. It never goes online.

![The open notch with music, files, clipboard history, notes, saved windows and window layouts](docs/notch.jpg)

- **Window layouts.** Drag a window up to the notch and drop it on a layout: halves, thirds, quarters, centered, full screen, or back to its previous size. An outline shows where it will land.
- **Saved arrangements.** Save where your windows are, and put them all back with one click. Give arrangements names, update them, and let NotchPal open apps that are not running.
- **Music.** Album cover, title, position and playback buttons for whatever is playing, including Spotify, Apple Music and browser tabs. The cover also shows beside the closed notch.
- **Files.** Drop files on the notch to park them there. Then drag them out somewhere else, copy and paste, copy or move them to a folder, AirDrop them, or [convert them](#conversions), for example Word to PDF or HEIC to JPEG.
- **Merge PDFs** into one, in the order you added them or by name.
- **Copy text from images** such as screenshots, scans and photos, recognized on your Mac.
- **Quick notes.** Jot something down without leaving the app you are in. Notes save themselves, and deleting one can be undone.
- **Clipboard history.** Get back text, images and files you copied before. It is off until you turn it on, lives in memory only, and skips passwords and other private items.
- **Volume and brightness** beside the notch when they change, instead of the display of macOS.

NotchPal does not show the time, calendar, battery or anything else the menu bar already does. Each feature has its own switch, and so does the menu bar icon.

On macOS 26 and later the open notch is Liquid Glass. Earlier versions get a blurred material.

Each feature has a tab of its own, so the notch shows one thing at a time. It opens on the tab you used last, or one you choose, and switches to Files by itself when you drag a file in. Tabs of features that are off are not there.

## Install

You need a MacBook with a notch and macOS 14 or later. NotchPal is free, and there is no account to make.

1. **Download** `NotchPal.zip` from the [latest release](https://github.com/kaiserskim/notchpal/releases/latest) and double-click it to unpack it.
2. **Move NotchPal to your Applications folder** and open it. macOS says that it could not check the app, because NotchPal is not signed with a paid Apple developer account. Close that message without moving the app to the Trash.
3. **Open it anyway:** go to System Settings › Privacy & Security, scroll down to the message about NotchPal and click **Open Anyway**. You only do this once per version.
4. **Follow the setup guide** that opens. You pick the features you want, and it walks you through the one permission that window layouts, saved arrangements and the volume and brightness keys need: click **Allow…** and follow the steps on the page. Everything else works without it. On macOS 27.3 and later, macOS no longer asks by itself: click **+** in the list that opens, choose NotchPal, then **Override System Protections**.
5. **Point at the notch** to open it. Settings are behind the gear in the notch and the menu bar icon, and so is the guide, in Settings › General.

Only use Open Anyway for a copy from this page. If you would rather not trust a download, [build it yourself](#build).

### Update

NotchPal never goes online, so it cannot tell you about new versions. Look at the [releases page](https://github.com/kaiserskim/notchpal/releases) now and then. To update, quit NotchPal from its menu bar icon, replace it in your Applications folder with the new version, and repeat step 3. macOS takes the permission away with every new version, so NotchPal then asks for it again. Your settings and notes stay.

### Uninstall

Turn off opening at login in Settings › General if you turned it on, quit NotchPal, and move it to the Trash. Notes and saved arrangements are in `~/Library/Application Support/NotchPal`; delete that folder too if you do not want to keep them. Then remove NotchPal from System Settings › Privacy & Security › Accessibility, or from System & App Protection Override on macOS 27.3 and later.

## Settings

![The General and Files pages of Settings](docs/settings.jpg)

Every feature can be turned on and off by itself, in Settings or from the menu bar icon. A preview on each page shows what the options do.

| Page | What you can change |
| --- | --- |
| General | Open the notch by pointing or clicking, how long to wait, which tab it opens on, the order of the tabs, haptic feedback, the menu bar icon, opening at login |
| Music | Album cover beside the notch, colors of the album in the notch |
| Files | Save new files next to the original or in Downloads, merging PDFs and their order, copying text from images with or without line breaks |
| Clipboard | How many items to remember and for how long, forgetting them when the screen locks, images, apps to leave out |
| Notes | Text size, fixed-width font |
| Windows | Opening apps that are not running, more layouts, space between windows |
| Volume & Brightness | Each on its own, replacing the display of macOS, a bar or a number, how long it shows |

## Requirements

A MacBook with a notch (any MacBook Air or Pro that has one) and macOS 14 or later. "Scale to fit below built-in camera" hides the notch and must be off.

Notches are not all the same size. How many points they take up depends on the model and on the display scaling, roughly from 125 × 22 with the largest text to 220 × 38 with "More Space". NotchPal knows no list of models: it asks macOS for the space beside the camera each time the screen changes, so future sizes work as well.

The MacBook Pro of late 2026 has a floating Dynamic Island in place of the notch, which macOS uses itself. There NotchPal opens below the menu bar when you point at the island, leaves clicks and the display of what is playing to macOS, and shows nothing while it is closed.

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

## Use

| To | Do this |
| --- | --- |
| Open the notch | Rest the pointer on it, or click it |
| Switch between features | Click a tab to the left of the notch |
| Arrange a window | Drag it by the title bar up to the notch, then drop it on a layout |
| Add files | Drag them to the notch, or open it and press Paste |
| Act on some files only | Click them (⌘-click for several); with no selection, buttons act on all |
| Take a file off the shelf | Point at it and click the ×; the file itself stays where it is |
| Merge PDFs | With two or more PDFs on the shelf or selected, click Merge |
| Copy the text in an image | With images on the shelf or selected, click Copy Text |
| Copy something again | Turn on Clipboard History, then click an entry in the Clipboard tab |
| Write a note | Click New Note in the Notes tab and type; Esc or a click elsewhere closes the notch |
| Save where windows are | Click Save Current Windows in the Windows tab; click the picture to get them back |
| Rename or update an arrangement | Right-click it |
| Change volume or brightness in quarter steps | Hold ⇧⌥ with the keys, as usual |
| Turn features on or off | Use the menu bar icon, or Settings |
| Change the order of the tabs | Drag them in Settings › General |
| Open Settings | Use the menu bar icon or the gear in the notch, or open NotchPal again |

### Permissions

- **Accessibility** is needed to move other apps' windows, and to handle the volume and brightness keys. macOS 27 calls it **Device Control and Data Access**, and from 27.3 on **System & App Protection Override**. macOS warns about it in strong words, because it allows much more than NotchPal uses it for. If you pick **Choose Apps** instead of **Override System Protections**, window layouts only work with those apps, and macOS may go on showing volume and brightness itself. NotchPal only asks macOS for the special keys of the top row; what you type is never sent to it. Builds signed ad hoc, the default, lose this permission with every new version, and NotchPal asks for it again when it starts. To keep it, sign with your own certificate using `SIGN_IDENTITY="Apple Development: …" scripts/build-app.sh`.
- **Automation** is asked for only if Pages, Numbers or Keynote is used for a conversion.
- **Paste from Other Apps** is a permission of newer versions of macOS. Clipboard history needs it, and the Paste button may make macOS ask. If macOS is set to ask every time, the history stays empty instead of bringing up a question whenever you copy something.
- **Folders** such as Downloads: macOS may ask the first time NotchPal saves a file there.

### Volume and brightness

NotchPal takes over the volume and brightness keys, so that macOS does not show the same thing a second time. That can be turned off in Settings, and then both are shown. If the sound output has no volume of its own, or the pointer is on an external display, the keys work as they always did. There is no public API for the brightness of the built-in display, so a macOS update could break that part; the keys then go to macOS again.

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

Results are saved next to the original, or in Downloads if you choose that in Settings. Originals are never changed and existing files are never overwritten.

Word to PDF is as good as the app doing it. NotchPal uses LibreOffice if it is installed, then Pages. With neither, it falls back to the text engine in macOS, which leaves out images, headers and footers, and it tells you so. Animated GIFs convert as their first frame. Markdown is treated as plain text.

## Privacy and security

- NotchPal makes no network connections and collects nothing. Every build is checked for code that could. Everything, including reading the text in images, happens on your Mac.
- Clipboard history is kept in memory only and never written to disk. It is gone when NotchPal quits, when you turn it off, or after the time you choose. Whatever apps mark as private is skipped without being read, and so is anything copied in a password manager, in apps you pick, or on another device.
- Notes and window arrangements are files in `~/Library/Application Support/NotchPal` that only your user account can read. They are not encrypted, so do not keep passwords in them. Arrangements hold apps and positions, not window titles.
- Files are converted, merged and read in a separate process that has no network access and can write only to temporary folders; NotchPal then puts the result next to the original. A damaged or malicious file can make a conversion fail, not take down the notch. Pages, Numbers and Keynote are the exception: they do the export themselves, under their own rules.
- LibreOffice is only started if it carries The Document Foundation's signature.
- Titles, times and covers reported by players and web pages are limited in size and checked before they are shown.

## How it works

`Sources/NotchPalCore` holds the logic that needs no Mac (geometry, layouts, decoding, conversion rules) and is covered by tests that also run on Linux. `Sources/NotchPal` is the app.

macOS has no public API for reading what other apps are playing. NotchPal uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter), which relies on a private framework, so a macOS update could break the music controls until the adapter is updated.

## License

MIT. The bundled mediaremote-adapter is BSD 3-Clause.
