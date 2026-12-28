// What the interface tests share: real mouse and keyboard events, screenshots,
// and finding things the way VoiceOver does. All coordinates have a top-left origin.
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
func scroll(_ lines: Int32) {
    CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)!.post(tap: .cghidEventTap)
}
func release() {
    post(.leftMouseUp, pointer); pause(0.15)
    // A busy machine can lose an event, and then everything after it is still a drag.
    guard CGEventSource.buttonState(.combinedSessionState, button: .left) else { return }
    print("  the release got lost, once more"); post(.leftMouseUp, pointer)
}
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

// Keyboard
func type(_ text: String) {
    for character in text {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: character == "\n" ? 36 : 0, keyDown: down)!
            if character != "\n" { let units = Array(String(character).utf16); e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            e.flags = []
            e.post(tap: .cghidEventTap)
        }
        pause(0.03)
    }
    pause(0.3)
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap); pause(0.05)
    }
    pause(0.3)
}
/// Volume and brightness keys: 0 up, 1 down, 7 mute, 2 brighter, 3 darker.
func mediaKey(_ code: Int, _ flags: NSEvent.ModifierFlags = []) {
    for state in [0xA, 0xB] {
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)).union(flags),
                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: code << 16 | state << 8, data2: -1)!
            .cgEvent!.post(tap: .cghidEventTap)
        pause(0.05)
    }
    pause(0.25)
}

// Settings
func settingsFrame() -> CGRect? { windows("NotchPal").first { $0.layer == 0 }?.frame }
func openSettings() { shell("/usr/bin/open", ["build/NotchPal.app"]); _ = eventually { settingsFrame() != nil }; pause(0.8) }
func closeSettings() { if let f = settingsFrame() { click(CGPoint(x: f.minX + 20, y: f.minY + 20)); pause(0.5) } }
/// The setup guide has a lower title bar.
func closeGuide() { if let f = settingsFrame() { click(CGPoint(x: f.minX + 20, y: f.minY + 15)); pause(0.5) } }
func settingsShot(_ name: String) {
    guard let f = settingsFrame() else { return check("settings window for \(name)", false) }
    move(CGPoint(x: f.maxX + 40, y: f.maxY + 20)); pause(0.3)
    let r = f.insetBy(dx: -24, dy: -20).intersection(screen)
    shell("/usr/sbin/screencapture", ["-x", "-R\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", shots.appendingPathComponent(name + ".png").path])
}
/// An element of the Settings window, right (or left) of where its sidebar ends.
func setting(_ label: String, inSidebar: Bool = false) -> CGPoint? {
    guard let app = running().first, let f = settingsFrame() else { return nil }
    return find(AXUIElementCreateApplication(app.processIdentifier)) { e in
        guard [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute].contains(where: { attribute(e, $0) as? String == label }),
              attribute(e, kAXPositionAttribute) != nil, attribute(e, kAXSizeAttribute) != nil else { return false }
        let p = center(e)
        // The window and its title have the same text as some rows.
        return attribute(e, kAXRoleAttribute) as? String != kAXWindowRole && p.x > f.minX && p.x < f.maxX && (p.x < f.minX + 220) == inSidebar && !(p.y > f.minY && p.y < f.minY + 52)
    }.map(center)
}
/// Controls of a window in the background only react to the second click.
func activateSettings() {
    guard let f = settingsFrame(), !frontApp().contains("app.notchpal.NotchPal") else { return }
    click(CGPoint(x: f.maxX - 60, y: f.minY + 14)); pause(0.3)
}
func openPage(_ title: String) {
    activateSettings()
    guard let p = setting(title, inSidebar: true) else { return check("find settings page \(title)", false) }
    click(p); pause(0.6)
}
/// Where a row is, scrolling to it if needed.
func row(_ label: String) -> CGPoint? {
    activateSettings()
    guard let f = settingsFrame() else { return nil }
    func visible() -> CGPoint? { setting(label).flatMap { $0.y > f.minY + 60 && $0.y < f.maxY - 24 ? $0 : nil } }
    // What Accessibility knows about a new page can take a moment.
    for _ in 0..<4 {
        if let p = visible() { return p }
        pause(0.3)
    }
    for direction in [Int32(-4), 4] {
        for _ in 0..<10 {
            if let p = visible() { return p }
            move(CGPoint(x: f.maxX - 140, y: f.midY))
            scroll(direction)
            pause(0.25)
        }
    }
    check("find setting \(label)", false)
    return nil
}
/// Switches sit at the right end of their row.
func toggle(_ label: String) {
    guard let p = row(label), let f = settingsFrame() else { return }
    click(CGPoint(x: f.maxX - 46, y: p.y)); pause(0.6)
}
/// Picks from a pop-up menu, which is at the right end too.
func choose(_ label: String, _ option: String) {
    guard let p = row(label), let f = settingsFrame() else { return }
    click(CGPoint(x: f.maxX - 60, y: p.y)); pause(0.5)
    chooseFromMenu(option); pause(0.4)
}
/// Drags the knob of a slider to a fraction of its length.
func slide(_ label: String, to fraction: CGFloat) {
    guard row(label) != nil, let app = running().first, let slider = find(AXUIElementCreateApplication(app.processIdentifier), {
        attribute($0, kAXRoleAttribute) as? String == "AXSlider" && (attribute($0, kAXDescriptionAttribute) as? String == label || attribute($0, kAXTitleAttribute) as? String == label)
    }) else { return check("find slider \(label)", false) }
    let middle = center(slider); var size = CGSize.zero
    AXValueGetValue(attribute(slider, kAXSizeAttribute) as! AXValue, .cgSize, &size)
    let low = (attribute(slider, kAXMinValueAttribute) as? NSNumber)?.doubleValue ?? 0, high = (attribute(slider, kAXMaxValueAttribute) as? NSNumber)?.doubleValue ?? 1
    let now = CGFloat((((attribute(slider, kAXValueAttribute) as? NSNumber)?.doubleValue ?? low) - low) / (high - low))
    let left = middle.x - size.width / 2 + 8, length = size.width - 16
    press(CGPoint(x: left + length * now, y: middle.y)); drag(CGPoint(x: left + length * fraction, y: middle.y)); release(); pause(0.5)
}
func preference(_ key: String) -> String { shell("/usr/bin/defaults", ["read", "app.notchpal.NotchPal", key]) }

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

var notchHeight: CGFloat = 32
/// Where the content starts: at the top, or below an island.
var contentTop: CGFloat = 0
/// Any shape of notch, unlike isExpanded().
func isOpen() -> Bool { element("Settings", role: "AXButton") != nil }
func openNotch() { move(CGPoint(x: midX, y: 60)); move(CGPoint(x: midX, y: 0)); pause(0.7); move(CGPoint(x: midX, y: 45)) }

let visible = { () -> CGRect in
    let s = NSScreen.main!; let v = s.visibleFrame
    return CGRect(x: v.minX, y: s.frame.maxY - v.maxY, width: v.width, height: v.height)
}()

// Window layouts
func textEdit() -> CGRect { windows("TextEdit").first { $0.layer == 0 }?.frame ?? .zero }
func openTextEdit() { shell("/usr/bin/open", ["-a", "TextEdit", work.appendingPathComponent("window.txt").path]); _ = eventually { textEdit() != .zero }; pause(1.5) }
func quitTextEdit() {
    // No questions about unsaved changes.
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first?.forceTerminate(); pause(1.5)
}
func placeTextEdit(_ frame: CGRect) {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first,
          let window = (attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement])?.first else { return }
    var origin = frame.origin, size = frame.size
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
    pause(0.6)
}
/// Beside the title, because a click on that renames the document.
func grab() { let f = textEdit(); press(CGPoint(x: f.minX + 300, y: f.minY + 12)) }
let pickerWidth = { (tiles: CGFloat) in 48 + tiles * 94 - 10 }
/// Point in tile `index` at a fraction of its size.
func tile(_ index: Int, _ fx: CGFloat, _ fy: CGFloat, tiles: CGFloat) -> CGPoint {
    CGPoint(x: midX - pickerWidth(tiles) / 2 + 24 + CGFloat(index) * 94 + 84 * fx, y: contentTop + notchHeight + 12 + 56 * fy)
}
func snap(to p: CGPoint, name: String? = nil) {
    grab(); drag(CGPoint(x: midX, y: 60)); drag(CGPoint(x: midX, y: 14)); pause(0.5)
    if let name { shot(name + "-picker") }
    drag(p); pause(0.4)
    if let name { shot(name + "-target", full: true) }
    release(); pause(1.3)
}

func openStatusMenu() { if let item = extras() { click(center(item)); pause(0.6) } }
func rightClick(_ p: CGPoint) {
    move(p); pause(0.1)
    post(.rightMouseDown, p, button: .right); pause(0.05); post(.rightMouseUp, p, button: .right); pause(0.6)
}
func leave() { move(away); pause(0.9) }
/// Through Accessibility, because asking TextEdit itself needs a permission.
func textEditText() -> String {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").first,
          let area = find(AXUIElementCreateApplication(app.processIdentifier), { attribute($0, kAXRoleAttribute) as? String == "AXTextArea" }) else { return "" }
    return attribute(area, kAXValueAttribute) as? String ?? ""
}
func frontApp() -> String { shell("/usr/bin/lsappinfo", ["info", "-only", "bundleid", shell("/usr/bin/lsappinfo", ["front"])]) }
func volume() -> Int { Int(shell("/usr/bin/osascript", ["-e", "output volume of (get volume settings)"])) ?? -1 }
func isMuted() -> Bool { shell("/usr/bin/osascript", ["-e", "output muted of (get volume settings)"]) == "true" }
func quit() { running().first?.terminate(); _ = eventually { running().isEmpty } }
func launch(notch: String = "1", macOS: String? = nil) {
    let version = macOS.map { ["--env", "NOTCHPAL_SIMULATE_MACOS=\($0)"] } ?? []
    shell("/usr/bin/open", ["--env", "NOTCHPAL_SIMULATE_NOTCH=\(notch)"] + version + ["build/NotchPal.app"]); pause(3)
}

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

/// Prints what this runs on, and picks a colorful desktop, to see the glass.
func prepare() {
    // Every line right away, so that the log shows how long things take.
    setvbuf(stdout, nil, _IOLBF, 0)
    print("screen \(screen), \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("visible \(visible)")
    let desktops = ["/System/Library/CoreServices/DefaultDesktop.heic", "/System/Library/Desktop Pictures/Sequoia Sunrise.heic"]
    if let picture = desktops.first(where: { FileManager.default.fileExists(atPath: $0) }) {
        try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: picture), for: NSScreen.main!, options: [:])
    }
    move(away); pause(1)
}
func finish() -> Never { print("\(failures) failed"); exit(failures == 0 ? 0 : 1) }
