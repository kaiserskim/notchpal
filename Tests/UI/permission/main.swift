// The way it is on a new Mac: without the Accessibility permission, but with an
// entry for an earlier build, which macOS shows as allowed although it is not.
import AppKit

prepare()
let hint = "Needs permission to move windows. Drop here to allow it.", choose = "Drop the window on a layout"
/// The prompt of macOS, or the list in System Settings.
func isAsked() -> Bool { !windows("universalAccessAuthWarn").isEmpty || !windows("System Settings").isEmpty }
func dismiss() { for name in ["universalAccessAuthWarn", "System Settings"] { shell("/usr/bin/killall", [name]) }; pause(1.5) }
let start = CGRect(x: 200, y: 300, width: 620, height: 400)
/// As far as the window goes. The pointer stays on its title bar, below the notch.
let stop = CGPoint(x: midX + 20, y: 52)

/// What System Settings does when the switch is flipped. Without announcing it,
/// macOS keeps giving running apps the old answer.
func setAccess(_ isOn: Bool) {
    // macOS writes to the same database after it has asked.
    pause(2)
    func sql(_ statement: String) -> String {
        shell("/usr/bin/sudo", ["/usr/bin/sqlite3", "-cmd", ".timeout 5000", "/Library/Application Support/com.apple.TCC/TCC.db", statement])
    }
    let output = sql(isOn ? """
        INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier)
        VALUES ('kTCCServiceAccessibility', 'app.notchpal.NotchPal', 0, 2, 4, 1, 0, 'UNUSED');
        """ : "DELETE FROM access WHERE service = 'kTCCServiceAccessibility' AND client = 'app.notchpal.NotchPal';")
    if !output.isEmpty { print("  sqlite3: \(output)") }
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.apple.accessibility.api"), object: nil, userInfo: nil, deliverImmediately: true)
    pause(1)
    // The test needs this permission too, and has it from the same database.
    guard !AXIsProcessTrusted() else { return }
    print("  the test lost its own permission: \(sql("PRAGMA integrity_check; SELECT client, auth_value FROM access WHERE service = 'kTCCServiceAccessibility';").replacingOccurrences(of: "\n", with: " ; "))")
    shell("/usr/bin/sudo", ["/usr/bin/killall", "tccd"])
    print("  after restarting tccd: \(eventually { AXIsProcessTrusted() })")
}
/// Clicks a button of the guide, and waits for the next step to slide in.
func press(button: String) { activateSettings(); clickElement(button, role: "AXButton"); pause(0.9) }
let access = "Give NotchPal permission", trial = "Try it out", renewal = "Allow NotchPal again"

// 1. The guide on first launch
check("starts with a welcome", element("Welcome to NotchPal") != nil); settingsShot("g0-welcome")
press(button: "Get Started"); check("then the features", element("What should it do?") != nil); settingsShot("g1-features")
for feature in ["Saved Arrangements", "Window Layouts", "Volume & Brightness"] { toggle(feature) }
press(button: "Continue"); check("no permission to ask for without windows and levels", element(trial) != nil && element(access) == nil); settingsShot("g2-trial-without")
press(button: "Back"); check("goes back", element("What should it do?") != nil)
for feature in ["Saved Arrangements", "Window Layouts", "Volume & Brightness"] { toggle(feature) }
check("features are on again", ["showArrangements", "windowSnapping", "showLevels"].allSatisfy { preference($0) == "1" })
press(button: "Continue"); check("asks for the permission with them", element(access) != nil); settingsShot("g3-access")
if let p = setting("Allow…") { click(p) } else { check("find Allow… in the guide", false) }
check("Allow… in the guide leads to the permission", eventually(isAsked)); pause(2); shot("g4-asked", full: true); dismiss()
press(button: "Not Now"); check("the permission can wait", element(trial) != nil); settingsShot("g5-trial-not-allowed")
check("only offers what works", element("Drag a window up to the notch") == nil && element("Press a volume key") != nil)
press(button: "Done"); check("closes at the end", settingsFrame() == nil)

// 2. Settings
openSettings()
check("General says what is missing", setting("Allow…") != nil); settingsShot("a0-general")
openPage("Volume & Brightness"); check("so does Volume & Brightness", setting("Allow…") != nil); settingsShot("a1-levels")
openPage("Windows"); settingsShot("a2-windows")
if let p = setting("Allow…") { click(p) } else { check("find Allow…", false) }
check("Allow… leads to the permission", eventually(isAsked)); pause(2); shot("a3-asked", full: true)
dismiss(); settingsShot("a4-hint"); closeSettings()

// 3. Dragging a window
openTextEdit(); placeTextEdit(start)
grab(); drag(stop); pause(0.6); shot("a5-drag", full: true)
check("the layouts come up when the window touches the notch", element(hint) != nil)
release(); pause(1.5); check("nothing is asked before a layout is chosen", !isAsked())
placeTextEdit(start)
grab(); drag(stop); pause(0.4); drag(tile(0, 0.25, 0.5, tiles: 5)); pause(0.4); release()
check("dropping it on a layout asks", eventually(isAsked)); pause(2); shot("a6-asked-again", full: true); dismiss()

// 4. The guide again, and this time the permission is given
openSettings(); openPage("General"); _ = row("Open Guide"); press(button: "Open Guide")
check("Settings opens the guide", element("Welcome to NotchPal") != nil && setting("Notes", inSidebar: true) == nil)
press(button: "Get Started"); press(button: "Continue")
if let p = setting("Allow…") { click(p) } else { check("find Allow… again", false) }
check("asks again", eventually(isAsked)); dismiss()
setAccess(true)
check("the guide notices", eventually { element("All set") != nil }); pause(0.6); settingsShot("g6-allowed")
check("and comes to the front", frontApp().contains("app.notchpal.NotchPal"))
press(button: "Continue"); check("offers to try windows now", element("Drag a window up to the notch") != nil); settingsShot("g7-trial")
openNotch(); pause(0.5); leave(); check("opening the notch counts", element("Works") != nil); settingsShot("g8-opened")
openTextEdit(); placeTextEdit(start) // in front of the guide, which is in the middle of the screen
grab(); drag(stop); pause(0.5); shot("a8-drag-allowed")
check("the layouts can be used", element(choose) != nil)
drag(tile(0, 0.25, 0.5, tiles: 5)); pause(0.4); release(); pause(1.3)
let half = CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
check("a window can be arranged", close(textEdit(), half), "\(textEdit())"); shot("a9-arranged", full: true)
check("one thing is left to try", element("You are all set") == nil)
mediaKey(1); mediaKey(0)
check("everything was tried", eventually { element("You are all set") != nil })
openSettings(); check("opening the app leads back to the guide", element("You are all set") != nil); settingsShot("g9-done")
press(button: "Done"); check("the guide closes", settingsFrame() == nil)
openSettings(); openPage("Windows"); check("Settings has nothing to ask", setting("Allow…") == nil); settingsShot("a7-allowed"); closeSettings()

// 5. Moving a window sideways along the menu bar is not about the notch
grab(); drag(CGPoint(x: midX, y: textEdit().minY + 12)); pause(0.5)
check("no layouts for a window that was up there before", element(choose) == nil); release()

// 6. A new version, which macOS does not know yet
quit(); setAccess(false); launch()
check("says so after an update", eventually { element(renewal) != nil }); settingsShot("h0-renewal")
closeGuide(); quit(); launch(); check("only once", settingsFrame() == nil)
setAccess(true); quit(); launch(); check("nothing to say while it is allowed", settingsFrame() == nil)
quit(); setAccess(false); launch(); pause(1)
setAccess(true); check("notices here too", eventually { element("All set") != nil })
press(button: "Done"); check("that is all there is", settingsFrame() == nil)

// 7. What macOS 27.3 and later need: nothing asks there, so NotchPal has to
// open the list itself and say what to do in it
quit(); setAccess(false); dismiss()
shell("/usr/bin/defaults", ["write", "app.notchpal.NotchPal", "hasFinishedSetup", "-bool", "NO"]); launch(macOS: "27.3")
press(button: "Get Started"); press(button: "Continue"); check("asks for the permission on macOS 27.3", element(access) != nil)
check("explains the + button", element("Click + below the list and choose NotchPal") != nil)
check("and what to choose", element("Choose Override System Protections and confirm") != nil); settingsShot("i0-by-hand")
for time in ["first", "second"] {
    if let p = setting("Allow…") { click(p) } else { check("find Allow… for macOS 27.3", false) }
    check("System Settings opens the \(time) time", eventually { !windows("System Settings").isEmpty }); pause(2); shot("i1-\(time)", full: true); dismiss()
}
closeGuide(); openSettings(); openPage("Windows"); if let p = setting("Allow…") { click(p) }; pause(3); dismiss(); settingsShot("i2-hint"); closeSettings()

// 8. Before that, a second click does not rely on the question of macOS
quit(); launch(); openSettings(); openPage("Windows")
if let p = setting("Allow…") { click(p) }; check("macOS asks", eventually { !windows("universalAccessAuthWarn").isEmpty }); pause(2)
if let p = setting("Allow…") { click(p) }; check("a second click opens System Settings", eventually { !windows("System Settings").isEmpty }); shot("i3-both", full: true); dismiss()
finish()
