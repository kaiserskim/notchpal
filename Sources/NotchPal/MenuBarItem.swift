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
        let (left, right, top, bottom) = (1.65, 16.35, 1.65, 12.35), radius = 2.6
        let (notchLeft, notchRight, notchBottom, notchRadius) = (6.1, 11.9, 4.4, 1.2)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: notchLeft, y: top))
        path.appendArc(from: NSPoint(x: notchLeft, y: notchBottom), to: NSPoint(x: notchRight, y: notchBottom), radius: notchRadius)
        path.appendArc(from: NSPoint(x: notchRight, y: notchBottom), to: NSPoint(x: notchRight, y: top), radius: notchRadius)
        path.line(to: NSPoint(x: notchRight, y: top))
        path.appendArc(from: NSPoint(x: right, y: top), to: NSPoint(x: right, y: bottom), radius: radius)
        path.appendArc(from: NSPoint(x: right, y: bottom), to: NSPoint(x: left, y: bottom), radius: radius)
        path.appendArc(from: NSPoint(x: left, y: bottom), to: NSPoint(x: left, y: top), radius: radius)
        path.appendArc(from: NSPoint(x: left, y: top), to: NSPoint(x: notchLeft, y: top), radius: radius)
        path.close()
        path.lineWidth = 1.3
        path.lineJoinStyle = .round
        return path
    }()
}
