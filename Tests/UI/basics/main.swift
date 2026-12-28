// The three features NotchPal started with: windows, files and music.
import AppKit

prepare()

// 1. First launch
shot("01-first-launch", full: true)
check("the setup guide appears on first launch", element("Welcome to NotchPal") != nil)
if let f = settingsFrame() { check("the guide is centered", abs(f.midX - midX) < 20, "\(f)") }
closeGuide()
check("the guide can be closed right away", settingsFrame() == nil)
openSettings()
check("opening the app again leads to Settings", setting("Open Guide") != nil || setting("Music", inSidebar: true) != nil)
closeSettings()
check("settings window closes", settingsFrame() == nil)
check("notch panel is on screen", windows("NotchPal").contains { $0.layer > 20 })

// 2. Hover
move(away); pause(0.6); shot("02-closed")
print("CPU at rest: \(cpu())%")
check("closed at rest", !isExpanded())
openNotch(); pause(0.4); shot("03-open-empty")
check("opens on hover", isExpanded())
check("starts on the Music tab", isOnMusic())
selectTab("Files"); shot("03b-files-empty")
check("Files tab shows only files", isOnFiles())
selectTab("Music")
check("Music tab shows only music", isOnMusic())
move(away); pause(0.9)
check("closes when the pointer leaves", !isExpanded())

// 3. Window layouts
shell("/usr/bin/open", ["-a", "TextEdit", work.appendingPathComponent("window.txt").path]); pause(4)
script("tell application \"System Events\" to tell process \"TextEdit\" to set position of window 1 to {200, 260}")
script("tell application \"System Events\" to tell process \"TextEdit\" to set size of window 1 to {620, 400}")
pause(0.6)
let original = textEdit()
let half = CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
print("TextEdit starts at \(original)")
snap(to: tile(0, 0.25, 0.5, tiles: 5), name: "04-left")
check("left half", close(textEdit(), half), "\(textEdit()) want \(half)")
shot("05-left-done", full: true)
snap(to: tile(0, 0.75, 0.5, tiles: 6))
check("right half", close(textEdit(), half.offsetBy(dx: half.width, dy: 0)), "\(textEdit())")
snap(to: tile(2, 0.25, 0.75, tiles: 6))
check("bottom left quarter", close(textEdit(), CGRect(x: half.minX, y: visible.midY, width: half.width, height: visible.height / 2)), "\(textEdit())")
snap(to: tile(3, 0.5, 0.5, tiles: 6))
check("fill screen", close(textEdit(), visible), "\(textEdit())")
snap(to: tile(5, 0.5, 0.5, tiles: 6), name: "06-restore")
check("previous size", close(textEdit(), original), "\(textEdit()) want \(original)")

// Dragging out of the picker again must not snap
grab(); drag(CGPoint(x: midX, y: 14)); pause(0.4); drag(CGPoint(x: 700, y: 500)); pause(0.4); release(); pause(1)
check("leaving the picker cancels", abs(textEdit().width - original.width) <= 3, "\(textEdit())")
// Sliding a window that is already at the menu bar along it must not bring up layouts
let bar = visible.minY + 14
grab(); drag(CGPoint(x: midX - 250, y: bar)); release(); pause(0.6)
check("the window is at the menu bar", abs(textEdit().minY - visible.minY) <= 6, "\(textEdit())")
grab(); drag(CGPoint(x: midX, y: bar)); pause(0.4)
check("moving along the menu bar does not show layouts", !isExpanded()); shot("07-slide")
drag(CGPoint(x: 700, y: 500)); release(); pause(0.5)
script("tell application \"TextEdit\" to quit"); pause(1)

// 4. Files, dragged from a real Finder window
for (url, x) in [(files, 80), (dest, 700)] {
    script("""
    tell application "Finder"
        activate
        open (POSIX file "\(url.path)" as alias)
        delay 1
        set bounds of Finder window 1 to {\(x), 380, \(x + 560), 760}
        set current view of Finder window 1 to icon view
    end tell
    """)
}
pause(2)
for (index, name) in ["photo.png", "report.docx"].enumerated() {
    guard let p = icon(name) else { check("find \(name) in Finder", false); shot("08-finder", full: true); continue }
    press(p); drag(CGPoint(x: p.x + 20, y: p.y - 20)); drag(CGPoint(x: midX, y: 60)); pause(0.8)
    drag(CGPoint(x: midX + 60, y: 90)); pause(0.5)
    if index == 0 { shot("08-file-over-notch", full: true) }
    release(); pause(1)
    check("drop \(name) on the shelf", eventually { shelfCount() == index + 1 }, "\(shelfCount()) on shelf")
}
pause(0.5); shot("09-shelf")
check("dragging a file in switches to Files", isOnFiles())
check("originals stay in place", names(files) == ["photo.png", "report.docx"], "\(names(files))")

// 5. Convert both to PDF through the menu
if !isExpanded() { openNotch() }
clickElement("Convert"); pause(0.6); shot("10-convert-menu")
chooseFromMenu("PDF"); pause(4); shot("11-converted")
check("converted next to the originals", names(files) == ["photo.pdf", "photo.png", "report.docx", "report.pdf"], "\(names(files))")
clickElement("More"); pause(0.6); shot("11b-more-menu")
check("more menu has the folder actions", element("Move to Folder…", role: "AXMenuItem") != nil)
click(away); pause(0.5)

// 6. Paste an image
shell("/usr/bin/osascript", ["-e", "set the clipboard to (read (POSIX file \"\(files.path)/photo.png\") as «class PNGf»)"])
let before = shelfCount()
move(away); pause(0.9); openNotch(); clickElement("Paste"); pause(0.8); shot("12-pasted")
check("paste adds an image", shelfCount() == before + 1, "\(before) -> \(shelfCount())")

// 7. Drag a file out into another Finder window, then select and copy
if !isExpanded() { openNotch() }
let first = element("photo.png") ?? .zero
press(first); drag(CGPoint(x: first.x + 15, y: first.y + 20), steps: 8); drag(CGPoint(x: 1000, y: 620)); pause(1)
shot("13-drag-out", full: true); release(); pause(2)
check("drag out to Finder", names(dest).count == 1, "\(names(dest))")
move(away); pause(0.9); openNotch(); clickElement("report.docx"); pause(0.3)
clickElement("Copy"); pause(0.4); shot("14-selected-copied")
let copied = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
check("copy puts the selected file on the clipboard", copied.count == 1, "\(copied.map(\.lastPathComponent))")
let beforeRemoving = shelfCount()
if let p = element("report.docx") { move(CGPoint(x: p.x + 10, y: p.y - 20)); pause(0.5) }
shot("14b-hover-remove"); clickElement("Remove report.docx"); pause(0.4)
check("remove button takes one file off", shelfCount() == beforeRemoving - 1, "\(beforeRemoving) -> \(shelfCount())")
check("the file itself is kept", names(files).contains("report.docx"))
move(away); pause(0.9)

// 8. Music
let log = work.appendingPathComponent("player.log")
shell("/usr/bin/open", ["--env", "PLAYER_LOG=\(log.path)", work.appendingPathComponent("FakePlayer.app").path]); pause(5)
func commands() -> [String] { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
shot("15-wings")
let wing = work.appendingPathComponent("wing.png")
shell("/usr/sbin/screencapture", ["-x", "-R\(Int(midX) + 101),4,34,24", wing.path])
let wingImage = NSBitmapImageRep(data: try! Data(contentsOf: wing))!
let brightest = (0..<wingImage.pixelsWide).flatMap { x in (0..<wingImage.pixelsHigh).map { y in
    wingImage.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!.greenComponent } }.max()!
check("playing indicator is visible", brightest > 0.7, "\(brightest)")
print("CPU while music plays: \(cpu())%")
openNotch(); pause(0.4)
check("opens on the tab used last", isOnFiles())
selectTab("Music"); shot("16-music")
check("music has the notch to itself", isOnMusic())
clickElement("Pause"); pause(1.5); shot("17-paused")
check("play/pause reaches the player", commands().contains { ["toggle", "pause"].contains($0) }, "\(commands())")
clickElement("Next"); pause(1.5)
check("next reaches the player", commands().contains("next"), "\(commands())")
clickElement("Previous"); pause(1.5)
check("previous reaches the player", commands().contains("previous"), "\(commands())")
let play = element("Play") ?? element("Pause") ?? .zero
click(CGPoint(x: play.x, y: play.y + 32)); pause(1.5)
check("clicking the progress bar seeks", commands().contains { $0.hasPrefix("seek") }, "\(commands())")
shot("18-after-seek")
move(away); pause(1)
check("still running", !NSRunningApplication.runningApplications(withBundleIdentifier: "app.notchpal.NotchPal").isEmpty)

// 9. Menu bar icon and settings
check("menu bar icon is there", extras() != nil)
openStatusMenu(); shot("19-status-menu", full: true)
check("music helper is running", isHelperRunning())
chooseFromMenu("Music"); pause(1.5)
check("turning music off stops the helper", !isHelperRunning())
for feature in ["Notes", "Saved Arrangements"] { openStatusMenu(); chooseFromMenu(feature); pause(0.4) }
openNotch(); pause(0.4); shot("20-files-only"); check("files still work without the rest", isExpanded() && element("Copy") != nil)
check("no tabs with a single feature", element("Files", role: "AXButton") == nil)
move(away); pause(0.9)
openStatusMenu(); chooseFromMenu("Files"); pause(0.8); openNotch(); pause(0.4)
check("nothing opens with everything off", !isExpanded())
move(away); pause(0.4)
openStatusMenu(); chooseFromMenu("Files"); pause(0.5)
openStatusMenu(); chooseFromMenu("Music"); pause(2)
check("turning music on starts the helper", isHelperRunning())
openStatusMenu(); chooseFromMenu("Hide Menu Bar Icon"); pause(1)
check("menu bar icon can be hidden", extras() == nil)
openSettings(); shot("21-settings", full: true)
check("opening the app again shows Settings", settingsFrame() != nil)
toggle("Show in menu bar")
check("menu bar icon comes back from Settings", extras() != nil)
openPage("Windows"); toggle("Show more layouts"); shot("22-settings-changed", full: true)
closeSettings()
shell("/usr/bin/open", ["-a", "TextEdit", work.appendingPathComponent("window.txt").path]); pause(3)
grab(); drag(CGPoint(x: midX, y: 60)); drag(CGPoint(x: midX, y: 14)); pause(0.5); shot("23-all-layouts")
drag(CGPoint(x: 500, y: 600)); release(); pause(0.5)
// The glass takes on what is behind it, and white text stays readable on it
func glass() -> CGFloat {
    let c = pixel(midX, notchHeight + 156 - 9)
    return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
}
if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first,
   let window = (attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement])?.first {
    var origin = CGPoint(x: 60, y: 40), size = CGSize(width: 900, height: 640)
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
}
pause(0.8)
let behind = pixel(midX, notchHeight + 156 - 9).greenComponent
openNotch(); pause(0.8); shot("23b-over-white")
let overWhite = glass()
check("white window is behind the glass", behind > 0.9, "\(behind)")
print("glass over white: \(overWhite)")
check("glass lets the background through", overWhite > 0.1, "\(overWhite)")
check("text on the glass stays readable", overWhite < 0.46, "\(overWhite)")
move(away); pause(0.9)
script("tell application \"TextEdit\" to quit"); pause(1)

// 10. Quit and start again
let onShelf = shelfCount()
running().first?.terminate(); pause(2)
check("quits", running().isEmpty)
check("music helper stops with the app", !isHelperRunning())
shell("/usr/bin/open", ["--env", "NOTCHPAL_SIMULATE_NOTCH=1", "build/NotchPal.app"]); pause(4)
check("no window on second launch", settingsFrame() == nil)
openNotch(); pause(0.5); shot("24-relaunched")
check("opens after a restart", isExpanded())
check("the last tab survives a restart", isOnMusic())
check("shelf survives a restart", shelfCount() == onShelf, "\(shelfCount()) of \(onShelf)")
finish()
