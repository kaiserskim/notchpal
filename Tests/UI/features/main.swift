// Merging and reading text, clipboard history, notes, saved arrangements, and
// volume and brightness.
import AppKit
import PDFKit

prepare()
closeSettings()
let papers = work.appendingPathComponent("papers")
let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/NotchPal")
let clipboard = NSPasteboard.general
func copyFiles(_ names: [String]) { clipboard.clearContents(); clipboard.writeObjects(names.map { papers.appendingPathComponent($0) as NSURL }) }
func copyText(_ text: String, _ marker: String? = nil) {
    clipboard.clearContents(); clipboard.setString(text, forType: .string)
    if let marker { clipboard.setString("", forType: NSPasteboard.PasteboardType(marker)) }
    pause(1)
}
func pages(_ name: String) -> [String] {
    guard let pdf = PDFDocument(url: papers.appendingPathComponent(name)) else { return [] }
    return (0..<pdf.pageCount).map { pdf.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
}

// 1. Tabs
openNotch(); pause(0.4); shot("30-tabs")
check("notes and windows have tabs", element("Notes", role: "AXButton") != nil && element("Windows", role: "AXButton") != nil)
check("clipboard history is off at first", element("Clipboard", role: "AXButton") == nil)

// 2. Merge PDFs
selectTab("Files")
copyFiles(["Chapter 10.pdf", "Chapter 1.pdf"]); leave(); openNotch()
clickElement("Paste"); pause(0.8)
check("PDFs can be merged", element("Merge") != nil); shot("31-merge")
clickElement("Merge")
check("merged next to the originals", eventually { names(papers).contains("Merged.pdf") }, "\(names(papers))"); pause(0.8); shot("32-merged")
check("pages are in the order of the shelf", pages("Merged.pdf") == ["Chapter 10, page 1", "Chapter 10, page 2", "Chapter 10, page 3", "Chapter 1, page 1", "Chapter 1, page 2"], "\(pages("Merged.pdf"))")
check("a single PDF offers no merging", element("Merge") == nil)

// 3. Copy text from an image
copyFiles(["sign.png"]); leave(); openNotch(); clickElement("Paste"); pause(0.8)
check("PDFs and an image offer neither", element("Merge") == nil && element("Copy Text") == nil)
clickElement("sign.png"); pause(0.4)
check("images offer their text", element("Copy Text") != nil && element("Merge") == nil); shot("33-image")
clickElement("Copy Text")
check("text of the image is on the clipboard", eventually { clipboard.string(forType: .string) == "Meeting moved to Friday\nRoom 204, second floor" }, "\(clipboard.string(forType: .string) ?? "-")")
pause(0.4); shot("34-text-copied")
leave()

// 4. Clipboard history
copyText("copied before it was turned on")
openStatusMenu(); chooseFromMenu("Clipboard History"); pause(1)
copyText("https://example.com/a/rather/long/address?with=parameters")
copyText("Dear all,\n\nthe meeting has moved to Friday.")
copyText("hunter2", "org.nspasteboard.ConcealedType")
copyText("one-time code", "org.nspasteboard.TransientType")
copyFiles(["Chapter 1.pdf", "Chapter 2.pdf"]); pause(1)
clipboard.clearContents(); clipboard.setData(try! Data(contentsOf: papers.appendingPathComponent("sign.png")), forType: .png); pause(1)
copyText("Last thing")
openNotch(); selectTab("Clipboard"); pause(0.5); shot("35-clipboard")
check("copied text is listed", element("Last thing") != nil && element("Dear all, the meeting has moved to Friday.") != nil)
check("private items are skipped", element("hunter2") == nil && element("one-time code") == nil)
check("what was copied before turning it on is not there", element("copied before it was turned on") == nil)
clickElement("Dear all, the meeting has moved to Friday."); pause(0.4); shot("36-copied-again")
check("click copies again, with its lines", clipboard.string(forType: .string) == "Dear all,\n\nthe meeting has moved to Friday.")
if let p = element("Last thing") { move(p); pause(0.5) }
clickElement("Remove Last thing"); pause(0.4)
check("single entries can be removed", element("Last thing") == nil)
shell("/usr/bin/grep", ["-rl", "rather/long/address", support.path, NSHomeDirectory() + "/Library/Preferences/app.notchpal.NotchPal.plist"]).split(separator: "\n").forEach { check("history is not on disk", false, String($0)) }
clickElement("Clear"); pause(0.5); shot("37-clipboard-empty")
check("clear empties the list", element("What you copy next shows up here") != nil)
leave()

// 5. Notes, while TextEdit has the keyboard
openTextEdit(); placeTextEdit(CGRect(x: 60, y: 420, width: 500, height: 300))
click(CGPoint(x: 300, y: 600)); key(125, .maskCommand)
func savedNotes() -> String { (try? String(contentsOf: support.appendingPathComponent("notes.json"), encoding: .utf8)) ?? "" }
openNotch(); selectTab("Notes"); pause(0.4); shot("38-notes-empty")
clickElement("New Note"); pause(0.6)
type("Groceries\nMilk, eggs, 2 lemons"); shot("39-note")
check("note is saved", eventually { savedNotes().contains("Groceries\\nMilk, eggs, 2 lemons") }, savedNotes())
check("nothing was typed into the other app", !textEditText().contains("Groceries"), textEditText())
check("the other app stays active", frontApp().contains("com.apple.TextEdit"), frontApp())
move(away); pause(1.2)
check("stays open while typing", isExpanded())
type(" and bread"); check("typing goes on with the pointer elsewhere", eventually { savedNotes().contains("lemons and bread") })
key(0, .maskCommand); key(8, .maskCommand)
check("⌘A and ⌘C work", clipboard.string(forType: .string) == "Groceries\nMilk, eggs, 2 lemons and bread", clipboard.string(forType: .string) ?? "-")
key(53); pause(0.8)
check("Esc closes", !isExpanded())
type("back again") // TextEdit may turn it into "Back again".
check("the keyboard goes back to the other app", eventually { textEditText().lowercased().contains("back again") }, textEditText())
openNotch(); clickElement("New Note"); pause(0.5); type("Call the dentist"); pause(0.4); shot("40-two-notes")
check("the title follows the first line", element("Call the dentist", role: "AXButton") != nil)
if let p = element("Groceries", role: "AXButton") { move(p); pause(0.5) }
clickElement("Remove Groceries"); pause(0.5); shot("41-note-removed")
check("a note can be removed", element("Groceries", role: "AXButton") == nil)
clickElement("Undo"); pause(0.5)
check("removing can be undone", element("Groceries", role: "AXButton") != nil && savedNotes().contains("Groceries"))
click(CGPoint(x: 300, y: 600)); pause(0.8)
check("a click elsewhere closes", !isExpanded())
let permissions = (try? FileManager.default.attributesOfItem(atPath: support.appendingPathComponent("notes.json").path)[.posixPermissions] as? Int) ?? 0
check("only this user can read the notes", permissions == 0o600, String(permissions, radix: 8))

// 6. Saved arrangements
let place = CGRect(x: 100, y: 300, width: 600, height: 400), other = CGRect(x: 500, y: 200, width: 420, height: 320)
placeTextEdit(place)
openNotch(); selectTab("Windows"); pause(0.4); shot("42-arrangements-empty")
clickElement("Save Current Windows"); pause(0.8); shot("43-arrangement-saved")
let saved = { (try? String(contentsOf: support.appendingPathComponent("arrangements.json"), encoding: .utf8)) ?? "" }
check("arrangement is saved without titles", saved().contains("com.apple.TextEdit") && !saved().contains("window.txt"), saved())
leave(); placeTextEdit(other)
check("window was moved away", close(textEdit(), other), "\(textEdit())")
openNotch(); clickElement("Arrange TextEdit"); pause(1.5); shot("44-arranged", full: true)
check("window is back in place", close(textEdit(), place), "\(textEdit())")
clickElement("Undo"); pause(1.5)
check("arranging can be undone", close(textEdit(), other), "\(textEdit())")
quitTextEdit()
leave(); openNotch(); clickElement("Arrange TextEdit"); pause(2); shot("44b-app-is-closed")
check("closed apps stay closed at first", textEdit() == .zero && element("TextEdit has no open window.") != nil, "\(textEdit())")
leave(); openSettings(); openPage("Windows"); toggle("Open apps that are not running"); settingsShot("44c-open-apps"); closeSettings()
openNotch(); clickElement("Arrange TextEdit")
check("closed apps are opened and arranged", eventually { close(textEdit(), place) }, "\(textEdit())"); pause(1)
if !isExpanded() { openNotch() }
if let p = element("Arrange TextEdit") { rightClick(p); shot("45-arrangement-menu") }
chooseFromMenu("Rename…"); pause(0.6)
key(0, .maskCommand); type("Writing"); shot("46-renaming"); key(36); pause(0.6)
check("arrangement can be renamed", saved().contains("\"Writing\"") && element("Arrange Writing") != nil, saved())
if let p = element("Arrange Writing") { move(p); pause(0.5) }
clickElement("Remove Writing"); pause(0.5)
check("arrangement can be removed", !saved().contains("Writing"))
leave()

// 7. Volume and brightness
shell("/usr/bin/osascript", ["-e", "set volume output volume 50"]); pause(2.5)
mediaKey(0); shot("47-volume", full: true); shot("47b-volume")
check("volume key goes one step up", (55...57).contains(volume()), "\(volume())")
mediaKey(1); mediaKey(1)
check("and two steps down", (43...45).contains(volume()), "\(volume())")
mediaKey(1, [.shift, .option])
check("a quarter step with shift and option", (41...43).contains(volume()), "\(volume())")
mediaKey(7); shot("48-muted"); check("mute key", isMuted())
mediaKey(7); check("mute key again", !isMuted())
shell("/usr/bin/osascript", ["-e", "set volume output volume 80"]); pause(0.3)
func hasWings() -> Bool { let c = pixel(midX - 150, 10); return c.redComponent + c.greenComponent + c.blueComponent < 0.05 }
check("changes made elsewhere are shown too", hasWings()); shot("49-volume-elsewhere")
pause(3); check("goes away again", !hasWings()); shot("50-level-gone")
mediaKey(2); check("brightness is shown", hasWings()); shot("51-brightness")
openNotch(); mediaKey(0); shot("52-volume-open"); leave(); pause(2)
openStatusMenu(); chooseFromMenu("Volume & Brightness"); pause(0.6)
let unchanged = volume(); mediaKey(1); pause(0.4)
print("volume key with the feature off: \(unchanged) -> \(volume())"); check("turned off, nothing is shown", !hasWings())

// 8. No network, and little to do at rest
print("CPU at rest with everything on: \(cpu())%")
let pid = running().first.map { "\($0.processIdentifier)" } ?? "0"
let sockets = shell("/usr/sbin/lsof", ["-nP", "-a", "-i", "-p", pid])
check("no network connections", sockets.isEmpty, sockets)
print("memory: \(shell("/bin/ps", ["-o", "rss=", "-p", pid])) KB")
quit(); launch(); openNotch(); selectTab("Notes"); pause(0.5); shot("53-after-restart")
check("notes survive a restart", element("Groceries", role: "AXButton") != nil)
selectTab("Clipboard")
check("clipboard history does not", element("What you copy next shows up here") != nil)
finish()
