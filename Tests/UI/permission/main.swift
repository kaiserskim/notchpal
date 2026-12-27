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

// 1. Settings
check("General says what is missing", setting("Allow…") != nil); settingsShot("a0-general")
openPage("Volume & Brightness"); check("so does Volume & Brightness", setting("Allow…") != nil); settingsShot("a1-levels")
openPage("Windows"); settingsShot("a2-windows")
if let p = setting("Allow…") { click(p) } else { check("find Allow…", false) }
check("Allow… leads to the permission", eventually(isAsked)); pause(2); shot("a3-asked", full: true)
dismiss(); settingsShot("a4-hint"); closeSettings()

// 2. Dragging a window
openTextEdit(); placeTextEdit(start)
grab(); drag(stop); pause(0.6); shot("a5-drag", full: true)
check("the layouts come up when the window touches the notch", element(hint) != nil)
release(); pause(1.5); check("nothing is asked before a layout is chosen", !isAsked())
placeTextEdit(start)
grab(); drag(stop); pause(0.4); drag(tile(0, 0.25, 0.5, tiles: 5)); pause(0.4); release()
check("dropping it on a layout asks", eventually(isAsked)); pause(2); shot("a6-asked-again", full: true); dismiss()

// 3. The permission is given while NotchPal is running
shell("/usr/bin/sudo", ["/usr/bin/sqlite3", "/Library/Application Support/com.apple.TCC/TCC.db", """
    INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier_type, indirect_object_identifier)
    VALUES ('kTCCServiceAccessibility', 'app.notchpal.NotchPal', 0, 2, 4, 1, 0, 'UNUSED');
    """])
// System Settings announces it like this. Without that, macOS keeps giving running apps the old answer.
DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.apple.accessibility.api"), object: nil, userInfo: nil, deliverImmediately: true)
openSettings(); openPage("Windows"); check("Settings notices", eventually { setting("Allow…") == nil }); settingsShot("a7-allowed"); closeSettings()
placeTextEdit(start)
grab(); drag(stop); pause(0.5); shot("a8-drag-allowed")
check("the layouts can be used", element(choose) != nil)
drag(tile(0, 0.25, 0.5, tiles: 5)); pause(0.4); release(); pause(1.3)
let half = CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
check("a window can be arranged", close(textEdit(), half), "\(textEdit())"); shot("a9-arranged", full: true)

// 4. Moving a window sideways along the menu bar is not about the notch
grab(); drag(CGPoint(x: midX, y: textEdit().minY + 12)); pause(0.5)
check("no layouts for a window that was up there before", element(choose) == nil); release()
finish()
