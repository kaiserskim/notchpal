import AppKit
import Observation

/// Optional menu bar icon with the main switches and a way into Settings.
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    private let settings: Preferences
    private let openSettings: () -> Void
    private var item: NSStatusItem?
    private var removal: NSKeyValueObservation?

    init(settings: Preferences, openSettings: @escaping () -> Void) {
        self.settings = settings
        self.openSettings = openSettings
        super.init()
        track()
    }

    private func track() {
        let isShown = withObservationTracking { settings.showMenuBarIcon } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        if isShown, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = Self.icon
            item.button?.setAccessibilityLabel("NotchPal")
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            // Lets it be dragged out of the menu bar with ⌘, like those of macOS.
            item.behavior = .removalAllowed
            removal = item.observe(\.isVisible) { [settings] item, _ in
                MainActor.assumeIsolated { if !item.isVisible { settings.showMenuBarIcon = false } }
            }
            self.item = item
        } else if !isShown, let item {
            removal = nil
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = settings
        for feature in Feature.allCases {
            let item = ActionMenuItem(feature.title) { settings[keyPath: feature.isOn].toggle() }
            item.state = settings[keyPath: feature.isOn] ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Settings…", key: ",") { [openSettings] in openSettings() })
        menu.addItem(ActionMenuItem("Hide Menu Bar Icon") { settings.showMenuBarIcon = false })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Quit NotchPal", key: "q") { NSApp.terminate(nil) })
    }

    /// The outline of a display that dips around the notch, in one thin line
    /// like the symbols of macOS next to it.
    private static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 14), flipped: true) { _ in
            NSColor.black.setStroke()
            outline.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()

    private static let outline: NSBezierPath = {
        let (left, right, top, bottom, radius) = (1.65, 16.35, 1.65, 12.35, 2.8)
        let (notchLeft, notchRight, notchBottom) = (5.6, 12.4, 4.0)
        let corners: [(x: Double, y: Double, radius: Double)] = [
            (notchLeft, top, 0.6), (notchLeft, notchBottom, 1.1), (notchRight, notchBottom, 1.1), (notchRight, top, 0.6),
            (right, top, radius), (right, bottom, radius), (left, bottom, radius), (left, top, radius),
        ]
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 5, y: top))
        for (index, corner) in corners.enumerated() {
            let next = index + 1 < corners.count ? NSPoint(x: corners[index + 1].x, y: corners[index + 1].y) : NSPoint(x: 5, y: top)
            path.appendArc(from: NSPoint(x: corner.x, y: corner.y), to: next, radius: corner.radius)
        }
        path.close()
        path.lineWidth = 1.3
        path.lineJoinStyle = .round
        return path
    }()
}
