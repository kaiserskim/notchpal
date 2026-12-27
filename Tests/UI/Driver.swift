// Drives the running app with real mouse events and checks what happens.
// Run through Tests/UI/run.sh. All coordinates have a top-left origin.
import AppKit
import ApplicationServices

let work = URL(fileURLWithPath: CommandLine.arguments[1])
let shots = URL(fileURLWithPath: CommandLine.arguments[2])
let files = work.appendingPathComponent("files"), dest = work.appendingPathComponent("dest")
let screen = CGDisplayBounds(CGMainDisplayID())
let midX = screen.midX
var failures = 0

func pause(_ s: Double) { usleep(useconds_t(s * 1_000_000)) }
func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print("\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : "  [\(detail)]")")
    if !ok { failures += 1 }
}
@discardableResult func shell(_ path: String, _ args: [String]) -> String {
    let p = Process(); let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = pipe; p.standardError = pipe
    try! p.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}
func script(_ source: String) { let out = shell("/usr/bin/osascript", ["-e", source]); if !out.isEmpty { print("  osascript: \(out)") } }
func shot(_ name: String, full: Bool = false) {
    let region = full ? [] : ["-R\(Int(midX) - 480),0,960,330"]
    shell("/usr/sbin/screencapture", ["-x", "-C"] + region + [shots.appendingPathComponent(name + ".png").path])
}
func pixel(_ x: CGFloat, _ y: CGFloat) -> NSColor {
    let url = work.appendingPathComponent("pixel.png")
    shell("/usr/sbin/screencapture", ["-x", "-R\(Int(x)),\(Int(y)),4,4", url.path])
    return NSBitmapImageRep(data: try! Data(contentsOf: url))!.colorAt(x: 1, y: 1)!.usingColorSpace(.sRGB)!
}
/// The top row of the open notch is black well beyond the notch and its wings.
func isExpanded() -> Bool {
    [(160, 6), (150, 12), (155, 20)].allSatisfy { x, y in
        let c = pixel(midX + CGFloat(x), CGFloat(y)); return c.redComponent + c.greenComponent + c.blueComponent < 0.05
    }
}

// Mouse
func post(_ type: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, clicks: Int64 = 1) {
    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)!
    e.setIntegerValueField(.mouseEventClickState, value: clicks)
    e.post(tap: .cghidEventTap)
}
var pointer = CGPoint(x: 20, y: 400)
func glide(to p: CGPoint, _ type: CGEventType, steps: Int = 30) {
    let from = pointer
    for i in 1...steps {
        let t = CGFloat(i) / CGFloat(steps)
        post(type, CGPoint(x: from.x + (p.x - from.x) * t, y: from.y + (p.y - from.y) * t)); pause(0.012)
    }
    pointer = p
}
func move(_ p: CGPoint) { glide(to: p, .mouseMoved) }
func click(_ p: CGPoint) { move(p); pause(0.1); post(.leftMouseDown, p); pause(0.05); post(.leftMouseUp, p); pause(0.3) }
func press(_ p: CGPoint) { move(p); pause(0.2); post(.leftMouseDown, p); pause(0.25) }
func drag(_ p: CGPoint, steps: Int = 40) { glide(to: p, .leftMouseDragged, steps: steps) }
func release() { post(.leftMouseUp, pointer) }
let away = CGPoint(x: 30, y: screen.maxY - 200)

// Windows
struct Win { let id: Int, layer: Int, frame: CGRect }
func windows(_ owner: String) -> [Win] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
    return list.filter { $0[kCGWindowOwnerName as String] as? String == owner }.map {
        Win(id: $0[kCGWindowNumber as String] as! Int, layer: $0[kCGWindowLayer as String] as! Int,
            frame: CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary)!)
    }
}
func close(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat = 3) -> Bool {
    abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
        && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
}
// Accessibility lookup of a Finder icon
func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, name as CFString, &v); return v
}
func find(_ e: AXUIElement, depth: Int = 0, _ match: (AXUIElement) -> Bool) -> AXUIElement? {
    if match(e) { return e }
    guard depth < 14 else { return nil }
    for child in attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let r = find(child, depth: depth + 1, match) { return r }
    }
    return nil
}
func center(_ e: AXUIElement) -> CGPoint {
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(attribute(e, kAXPositionAttribute) as! AXValue, .cgPoint, &p)
    AXValueGetValue(attribute(e, kAXSizeAttribute) as! AXValue, .cgSize, &s)
    return CGPoint(x: p.x + s.width / 2, y: p.y + s.height / 2)
}
func icon(_ name: String) -> CGPoint? {
    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")[0].processIdentifier
    return find(AXUIElementCreateApplication(pid)) { element in
        (attribute(element, kAXRoleAttribute) as? String) == "AXImage"
            && [kAXTitleAttribute, "AXFilename", kAXDescriptionAttribute].contains { attribute(element, $0) as? String == name }
    }.map(center)
}
/// Center of an element of NotchPal, found the way VoiceOver finds it.
func element(_ label: String, role: String? = nil) -> CGPoint? {
    guard let app = running().first else { return nil }
    return find(AXUIElementCreateApplication(app.processIdentifier)) { e in
        [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute].contains { attribute(e, $0) as? String == label }
            && (role == nil || attribute(e, kAXRoleAttribute) as? String == role)
    }.map(center)
}
func dump(_ e: AXUIElement, _ depth: Int = 0) {
    guard depth < 12 else { return }
    let text = [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].map { "\(attribute(e, $0) as? String ?? "-")" }
    print(String(repeating: " ", count: depth) + text.joined(separator: " | "))
    for child in attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { dump(child, depth + 1) }
}
var dumped = false
func clickElement(_ label: String, role: String? = nil) {
    if let p = element(label, role: role) { click(p); return }
    check("find \"\(label)\"", false)
    if !dumped, let app = running().first { dumped = true; dump(AXUIElementCreateApplication(app.processIdentifier)) }
}
func running() -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: "app.notchpal.NotchPal") }
/// Clicks the row of a menu that is open.
func chooseFromMenu(_ title: String) {
    guard let p = element(title, role: "AXMenuItem") else { check("find menu item \(title)", false); return }
    click(p)
}
func extras() -> AXUIElement? {
    guard let app = running().first, let bar = attribute(AXUIElementCreateApplication(app.processIdentifier), "AXExtrasMenuBar") else { return nil }
    return (attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement])?.first
}
func isHelperRunning() -> Bool { !shell("/usr/bin/pgrep", ["-f", "mediaremote-adapter.pl"]).isEmpty }
/// Which tab the open notch is on, judging by what it shows.
func isOnMusic() -> Bool { element("Convert") == nil && (element("Nothing playing") ?? element("Play") ?? element("Pause")) != nil }
func isOnFiles() -> Bool { element("Next") == nil && (element("Drop files here") ?? element("Convert")) != nil }
func selectTab(_ title: String) { clickElement(title, role: "AXButton"); pause(0.5) }
/// Waits for something that takes longer on a busy machine.
func eventually(_ condition: () -> Bool) -> Bool {
    for _ in 0..<20 { if condition() { return true }; pause(0.3) }
    return condition()
}
func names(_ url: URL) -> [String] { try! FileManager.default.contentsOfDirectory(atPath: url.path).filter { !$0.hasPrefix(".") }.sorted() }
func shelfCount() -> Int {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/NotchPal/shelf.json")
    return ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [Any])?.count ?? 0
}

let notchHeight: CGFloat = 32
func openNotch() { move(CGPoint(x: midX, y: 60)); move(CGPoint(x: midX, y: 0)); pause(0.7); move(CGPoint(x: midX, y: 45)) }

print("screen \(screen), \(ProcessInfo.processInfo.operatingSystemVersionString)")
let visible = { () -> CGRect in
    let s = NSScreen.main!; let v = s.visibleFrame
    return CGRect(x: v.minX, y: s.frame.maxY - v.maxY, width: v.width, height: v.height)
}()
print("visible \(visible)")

/// Average over a few seconds, all of NotchPal's processes.
func cpu() -> Double {
    func seconds() -> Double {
        ["NotchPal.app/Contents/MacOS/NotchPal", "mediaremote-adapter.pl"].reduce(0) { total, name in
            let pid = shell("/usr/bin/pgrep", ["-f", name]).split(separator: "\n").first.map(String.init) ?? "0"
            let parts = shell("/bin/ps", ["-o", "time=", "-p", pid]).split(separator: ":").compactMap { Double($0) }
            return total + parts.reduce(0) { $0 * 60 + $1 }
        }
    }
    let start = seconds(); pause(8)
    return ((seconds() - start) / 8 * 1000).rounded() / 10
}

// A colorful desktop, to see the glass
let desktops = ["/System/Library/CoreServices/DefaultDesktop.heic", "/System/Library/Desktop Pictures/Sequoia Sunrise.heic"]
if let picture = desktops.first(where: { FileManager.default.fileExists(atPath: $0) }) {
    try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: picture), for: NSScreen.main!, options: [:])
}

// 1. First launch
move(away); pause(1)
shot("01-first-launch", full: true)
let settings = windows("NotchPal").first { $0.layer == 0 }
check("settings window appears on first launch", settings != nil)
if let f = settings?.frame { check("settings window is centered", abs(f.midX - midX) < 20, "\(f)") }
if let f = settings?.frame { click(CGPoint(x: f.minX + 14, y: f.minY + 14)); pause(0.5) }
check("settings window closes", !windows("NotchPal").contains { $0.layer == 0 })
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
func textEdit() -> CGRect { windows("TextEdit").first { $0.layer == 0 }?.frame ?? .zero }
script("tell application \"System Events\" to tell process \"TextEdit\" to set position of window 1 to {200, 260}")
script("tell application \"System Events\" to tell process \"TextEdit\" to set size of window 1 to {620, 400}")
pause(0.6)
let original = textEdit()
func grab() { let f = textEdit(); press(CGPoint(x: f.minX + 110, y: f.minY + 12)) }
let pickerWidth = { (tiles: CGFloat) in 48 + tiles * 94 - 10 }
/// Point in tile `index` at a fraction of its size.
func tile(_ index: Int, _ fx: CGFloat, _ fy: CGFloat, tiles: CGFloat) -> CGPoint {
    CGPoint(x: midX - pickerWidth(tiles) / 2 + 24 + CGFloat(index) * 94 + 84 * fx, y: notchHeight + 12 + 56 * fy)
}
func snap(to p: CGPoint, name: String? = nil) {
    grab(); drag(CGPoint(x: midX, y: 60)); drag(CGPoint(x: midX, y: 14)); pause(0.5)
    if let name { shot(name + "-picker") }
    drag(p); pause(0.4)
    if let name { shot(name + "-target", full: true) }
    release(); pause(1.3)
}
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
// Sliding a window along the menu bar must not bring up layouts
grab(); let bar = visible.minY + 14; drag(CGPoint(x: midX - 250, y: bar)); drag(CGPoint(x: midX, y: bar)); pause(0.4)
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
func openStatusMenu() { if let item = extras() { click(center(item)); pause(0.6) } }
check("menu bar icon is there", extras() != nil)
openStatusMenu(); shot("19-status-menu", full: true)
check("music helper is running", isHelperRunning())
chooseFromMenu("Music"); pause(1.5)
check("turning music off stops the helper", !isHelperRunning())
openNotch(); pause(0.4); shot("20-files-only"); check("files still work without music", isExpanded() && element("Copy") != nil)
check("no tabs with a single feature", element("Files", role: "AXButton") == nil)
move(away); pause(0.9)
openStatusMenu(); chooseFromMenu("Files"); pause(0.8); openNotch(); pause(0.4)
check("nothing opens with music and files off", !isExpanded())
move(away); pause(0.4)
openStatusMenu(); chooseFromMenu("Files"); pause(0.5)
openStatusMenu(); chooseFromMenu("Music"); pause(2)
check("turning music on starts the helper", isHelperRunning())
openStatusMenu(); chooseFromMenu("Hide Menu Bar Icon"); pause(1)
check("menu bar icon can be hidden", extras() == nil)
shell("/usr/bin/open", ["build/NotchPal.app"]); pause(2); shot("21-settings", full: true)
check("opening the app again shows Settings", windows("NotchPal").contains { $0.layer == 0 })
/// Toggles sit at the right end of their row.
func toggle(_ row: String) {
    guard let y = element(row)?.y, let f = windows("NotchPal").first(where: { $0.layer == 0 })?.frame else { check("find setting \(row)", false); return }
    click(CGPoint(x: f.maxX - 46, y: y)); pause(0.8)
}
toggle("Show in menu bar")
check("menu bar icon comes back from Settings", extras() != nil)
toggle("Show more layouts"); toggle("Window Layouts"); shot("22-settings-changed", full: true)
toggle("Window Layouts")
if let f = windows("NotchPal").first(where: { $0.layer == 0 })?.frame { click(CGPoint(x: f.minX + 14, y: f.minY + 14)); pause(0.5) }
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
check("no settings window on second launch", !windows("NotchPal").contains { $0.layer == 0 })
openNotch(); pause(0.5); shot("24-relaunched")
check("opens after a restart", isExpanded())
check("the last tab survives a restart", isOnMusic())
check("shelf survives a restart", shelfCount() == onShelf, "\(shelfCount()) of \(onShelf)")
print("\(failures) failed")
exit(failures == 0 ? 0 : 1)
