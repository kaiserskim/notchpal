// Goes through every page of Settings, and checks that what is changed there
// changes the notch.
import AppKit
import PDFKit

prepare()
let papers = work.appendingPathComponent("papers"), clipboard = NSPasteboard.general
let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
func hasTab(_ title: String) -> Bool { element(title, role: "AXButton") != nil }
/// Titles of the tabs from left to right.
func tabs() -> [String] {
    ["Music", "Files", "Clipboard", "Notes", "Windows"].compactMap { title in element(title, role: "AXButton").map { (title, $0.x) } }
        .sorted { $0.1 < $1.1 }.map(\.0)
}

// 1. Every page, the way it is at first
check("no guide once it was finished", settingsFrame() == nil)
openSettings()
settingsShot("60-general")
for (index, page) in ["Music", "Files", "Clipboard", "Notes", "Windows", "Volume & Brightness"].enumerated() {
    openPage(page); settingsShot("6\(index + 1)-\(page.lowercased().replacingOccurrences(of: " & ", with: "-"))")
}

// 2. Each feature has a switch of its own
let switches = [("Music", "Music", "Music"), ("Files", "Files", "Files"), ("Notes", "Notes", "Notes"), ("Windows", "Saved Arrangements", "Windows")]
for (page, feature, tab) in switches {
    openPage(page); toggle(feature)
    if page == "Files" { settingsShot("67-files-off") }
    openNotch(); check("\(feature) can be turned off", !hasTab(tab), "\(tabs())")
    if page == "Files" { shot("68-notch-without-files") }
    leave(); toggle(feature)
    openNotch(); check("\(feature) can be turned on again", hasTab(tab), "\(tabs())"); leave()
}
openPage("Clipboard"); toggle("Clipboard History"); settingsShot("69-clipboard-on")
openNotch(); check("Clipboard History can be turned on", hasTab("Clipboard"), "\(tabs())"); shot("70-all-tabs"); leave()

// 3. Order of the tabs
openPage("General")
if let p = row("Notes") { rightClick(p) }
chooseFromMenu("Move Up"); pause(0.4)
openNotch(); check("a tab can be moved with the menu", tabs() == ["Music", "Files", "Notes", "Clipboard", "Windows"], "\(tabs())"); leave()
if let from = row("Windows"), let to = row("Music") {
    press(CGPoint(x: from.x, y: from.y)); drag(CGPoint(x: from.x, y: from.y - 12), steps: 10); drag(CGPoint(x: to.x, y: to.y - 12)); pause(0.5); release(); pause(0.8)
}
settingsShot("71-tab-order")
openNotch(); check("a tab can be dragged to another place", tabs() == ["Windows", "Music", "Files", "Notes", "Clipboard"], "\(tabs())"); shot("72-new-order"); leave()

// 4. How the notch opens
choose("Open it on", "Notes")
openNotch(); check("opens on the chosen tab", element("New Note") != nil); leave()
slide("Delay", to: 1); settingsShot("73-delay")
move(CGPoint(x: midX, y: 60)); move(CGPoint(x: midX, y: 0)); pause(0.1)
check("waits for the longer delay", !isExpanded(), preference("hoverDelay"))
pause(1.2); check("and opens then", isExpanded()); leave()
choose("Open the notch by", "Clicking it")
openNotch(); pause(1); check("pointing does not open it any more", !isExpanded())
click(CGPoint(x: midX, y: 8)); pause(0.6); check("clicking does", isExpanded()); leave()
settingsShot("74-by-click")
choose("Open the notch by", "Pointing at it"); slide("Delay", to: 0.1)
choose("Open it on", "The last tab")

// 5. Files
openPage("Files"); choose("Save new files", "In Downloads"); choose("Put them in order", "By name"); settingsShot("75-files-changed")
openNotch(); selectTab("Files")
clipboard.clearContents(); clipboard.writeObjects(["Chapter 10.pdf", "Chapter 2.pdf"].map { papers.appendingPathComponent($0) as NSURL })
leave(); openNotch(); clickElement("Paste"); pause(0.8); clickElement("Merge")
let merged = downloads.appendingPathComponent("Merged.pdf")
check("results go to Downloads", eventually { FileManager.default.fileExists(atPath: merged.path) }, "\(names(papers))")
check("merged by name, 2 before 10", PDFDocument(url: merged)?.page(at: 0)?.string?.contains("Chapter 2,") == true); shot("76-merged-by-name")
leave(); toggle("Merge PDFs")
openNotch(); clickElement("Chapter 2.pdf"); key(0, .maskCommand); check("merging can be turned off", element("Merge") == nil); leave()

// 6. Clipboard
openPage("Clipboard"); choose("Remember", "10 items"); choose("Forget them", "After 1 hour"); toggle("Include images")
if let p = row("Add App…") {
    click(p); pause(2); type("/"); pause(1); type("System/Applications/TextEdit.app"); pause(1); key(36); pause(1.5); key(36); pause(1.5)
}
settingsShot("77-clipboard-changed")
check("an app can be left out", preference("ignoredApps").contains("com.apple.TextEdit"), preference("ignoredApps"))
func copyText(_ text: String) { clipboard.clearContents(); clipboard.setString(text, forType: .string); pause(1) }
for number in 1...12 { copyText("entry \(number)") }
clipboard.clearContents(); clipboard.setData(try! Data(contentsOf: papers.appendingPathComponent("sign.png")), forType: .png); pause(1)
openTextEdit(); placeTextEdit(CGRect(x: 60, y: 420, width: 500, height: 300)); click(CGPoint(x: 300, y: 600)); key(0, .maskCommand); key(8, .maskCommand); pause(1)
openNotch(); selectTab("Clipboard"); pause(0.5); shot("78-ten-entries")
check("images can be left out", element("Image") == nil)
check("the app left out is left out", element("A window to move around.") == nil)
let isNewestFirst = element("entry 12") != nil
// Only what can be seen is there, so go to the end of the list.
move(CGPoint(x: midX, y: 90)); scroll(-20); pause(0.5); shot("78b-oldest-entry")
check("remembers as many as chosen", isNewestFirst && element("entry 3") != nil && element("entry 2") == nil); leave()

// 7. Notes
openSettings(); openPage("Notes"); clickElement("Large"); pause(0.4); toggle("Use a fixed-width font"); settingsShot("79-notes-changed")
openNotch(); selectTab("Notes"); clickElement("New Note"); pause(0.6); type("func hello() {\n    print(\"Large and fixed width\")\n}"); shot("80-notes-large")
key(53); pause(0.8)

// 8. Windows
openSettings(); openPage("Windows"); toggle("Show more layouts"); slide("Space between windows", to: 0.5); settingsShot("81-windows-changed")
let gap = CGFloat(Double(preference("windowGap")) ?? 0)
closeSettings(); openTextEdit(); placeTextEdit(CGRect(x: 200, y: 260, width: 620, height: 400))
grab(); drag(CGPoint(x: midX, y: 60)); drag(CGPoint(x: midX, y: 14)); pause(0.5); shot("82-more-layouts")
drag(tile(0, 0.25, 0.5, tiles: 8)); pause(0.4); release(); pause(1.3); shot("83-gap", full: true)
check("windows keep the chosen distance", gap > 0 && abs(textEdit().minX - visible.minX - gap) <= 3 && abs(textEdit().maxY - visible.maxY + gap) <= 3, "\(textEdit()), gap \(gap)")
quitTextEdit()

// 9. Volume and brightness
openSettings(); openPage("Volume & Brightness"); clickElement("Number"); pause(0.4); slide("Show it for", to: 1); toggle("Brightness"); settingsShot("84-levels-changed")
func hasWings() -> Bool { let c = pixel(midX - 150, 10); return c.redComponent + c.greenComponent + c.blueComponent < 0.05 }
shell("/usr/bin/osascript", ["-e", "set volume output volume 50"]); pause(5)
mediaKey(2); check("brightness can be left out", !hasWings())
mediaKey(0); shot("85-volume-number"); pause(2.5); check("shown for longer", hasWings()); pause(2); check("but not for ever", !hasWings())
toggle("Volume"); mediaKey(0); check("volume can be left out", !hasWings()); toggle("Volume")

// 10. Everything stays that way
closeSettings(); quit(); launch()
openNotch(); check("tabs keep their order after a restart", tabs() == ["Windows", "Music", "Files", "Notes", "Clipboard"], "\(tabs())"); leave()
openSettings(); openPage("Volume & Brightness"); settingsShot("86-after-restart")
check("settings survive a restart", preference("levelAsNumber") == "1" && preference("clipboardLimit") == "10", preference("levelAsNumber") + " " + preference("clipboardLimit"))
closeSettings()
openStatusMenu(); shot("87-menu", full: true); click(away)
if let icon = extras() {
    let p = center(icon)
    shell("/usr/sbin/screencapture", ["-x", "-R\(Int(p.x) - 60),0,240,\(Int(visible.minY))", shots.appendingPathComponent("88-menu-bar-icon.png").path])
}
finish()
