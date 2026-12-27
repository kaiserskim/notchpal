// The same app with the camera of every kind of MacBook: the smallest and the
// largest notch that display scaling makes, and the island of late 2026.
import AppKit

prepare()
closeSettings()

func capture(_ r: CGRect) -> NSBitmapImageRep {
    let url = work.appendingPathComponent("capture.png")
    shell("/usr/sbin/screencapture", ["-x", "-R\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", url.path])
    return NSBitmapImageRep(data: try! Data(contentsOf: url))!
}
let edge = [CGPoint.zero] + (0..<16).map { CGPoint(x: cos(CGFloat($0) * .pi / 8), y: sin(CGFloat($0) * .pi / 8)) }
/// Where pixels differ outside of the camera, which hides what is behind it.
func differences(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, in area: CGRect, camera: CGPath) -> [CGPoint] {
    let scale = CGFloat(a.pixelsWide) / area.width
    var found: [CGPoint] = []
    for y in 0..<a.pixelsHigh {
        for x in 0..<a.pixelsWide {
            let p = CGPoint(x: area.minX + (CGFloat(x) + 0.5) / scale, y: area.minY + (CGFloat(y) + 0.5) / scale)
            // One point for the soft edge of the camera itself, which is a window
            // here, and those start at whole points.
            if edge.contains(where: { camera.contains(CGPoint(x: p.x + $0.x, y: p.y + $0.y)) }) { continue }
            guard let c = a.colorAt(x: x, y: y), let d = b.colorAt(x: x, y: y) else { continue }
            if abs(c.redComponent - d.redComponent) + abs(c.greenComponent - d.greenComponent) + abs(c.blueComponent - d.blueComponent) > 0.12 { found.append(p) }
        }
    }
    return found
}

shell("/usr/bin/open", ["--env", "PLAYER_LOG=\(work.path)/player.log", work.appendingPathComponent("FakePlayer.app").path]); pause(2)
openTextEdit()
let start = CGRect(x: 200, y: 300, width: 620, height: 400)
let models: [(name: String, notch: CGSize, menuBar: CGFloat)] = [
    ("larger-text", CGSize(width: 125, height: 22), 0),
    ("default", CGSize(width: 185, height: 32), 0),
    ("more-space", CGSize(width: 220, height: 38), 0),
    ("island", CGSize(width: 59, height: 40), 45),
    ("island-more-space", CGSize(width: 70, height: 48), 54),
]
for (index, model) in models.enumerated() {
    let (w, h) = (model.notch.width, model.notch.height), isIsland = model.menuBar > 0
    contentTop = isIsland ? model.menuBar + 6 : 0
    notchHeight = isIsland ? 0 : h
    let hole = isIsland ? CGRect(x: midX - w / 2, y: model.menuBar - h, width: w, height: 2 * h - model.menuBar) : CGRect(x: midX - w / 2, y: 0, width: w, height: h)
    let camera = CGMutablePath()
    if isIsland { camera.addRoundedRect(in: hole, cornerWidth: hole.height / 2, cornerHeight: hole.height / 2) } else {
        camera.addRoundedRect(in: CGRect(x: hole.minX, y: -40, width: w, height: h + 40), cornerWidth: 11.2 * h / 32, cornerHeight: 11.2 * h / 32)
    }
    print("--- \(model.name): \(Int(w)) x \(Int(h))")
    quit(); shell("/usr/bin/defaults", ["write", "app.notchpal.NotchPal", "showMusicInNotch", "-bool", "NO"])
    leave()
    let area = CGRect(x: midX - w / 2 - 30, y: 0, width: w + 60, height: h + 40)
    let before = capture(area)
    launch(notch: "\(w)x\(h)x\(model.menuBar)"); pause(0.5)
    let extra = differences(before, capture(area), in: area, camera: camera)
    shot("9\(index)-\(model.name)-1-closed")
    check("nothing shows around the camera", extra.isEmpty, "\(extra.count) pixels \(extra.prefix(12))")
    quit(); shell("/usr/bin/defaults", ["write", "app.notchpal.NotchPal", "showMusicInNotch", "-bool", "YES"])
    launch(notch: "\(w)x\(h)x\(model.menuBar)"); pause(1.5)
    shot("9\(index)-\(model.name)-2-music")
    if isIsland {
        let withMusic = differences(before, capture(area), in: area, camera: camera)
        check("leaves music to the island of macOS", withMusic.isEmpty, "\(withMusic.count) pixels \(withMusic.prefix(12))")
    }

    openNotch(); pause(0.4); shot("9\(index)-\(model.name)-3-open")
    check("opens", isOpen())
    let tabs = ["Music", "Files", "Notes", "Windows"].compactMap { element($0, role: "AXButton") }
    if let gear = element("Settings", role: "AXButton"), tabs.count == 4 {
        let all = tabs + [gear]
        if isIsland {
            check("everything is below the menu bar", all.allSatisfy { $0.y > model.menuBar + 12 }, "\(all)")
        } else {
            check("nothing is behind the camera", tabs.allSatisfy { $0.x + 14 < hole.minX } && gear.x - 12 > hole.maxX, "\(all)")
            check("the tabs are level with the camera", all.allSatisfy { abs($0.y - max(h, 28) / 2) < 2 }, "\(all)")
        }
    } else { check("find all tabs", false, "\(tabs)") }
    selectTab("Files"); selectTab("Notes"); check("tabs can be clicked", element("New Note") != nil)
    if isIsland {
        click(CGPoint(x: midX, y: hole.midY)); pause(0.7)
        check("a click on the island makes room for that of macOS", !isOpen())
        pause(1); check("and it stays closed until the pointer comes back", !isOpen())
        leave(); openNotch(); check("then it opens again", isOpen())
    }
    leave(); check("closes", !isOpen())

    mediaKey(index % 2 == 0 ? 0 : 1); shot("9\(index)-\(model.name)-4-volume"); pause(2.2)
    placeTextEdit(start)
    grab(); drag(CGPoint(x: midX, y: 70)); drag(CGPoint(x: midX, y: 14)); pause(0.5)
    drag(tile(0, 0.25, 0.5, tiles: 5)); pause(0.4); shot("9\(index)-\(model.name)-5-layouts"); release(); pause(1.3)
    check("a window can be arranged", close(textEdit(), CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)), "\(textEdit())")
}
finish()
