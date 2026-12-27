import AppKit
import Observation

/// Optional menu bar icon with the main switches and a way into Settings.
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    private let settings: Preferences
    private let openSettings: () -> Void
    private var item: NSStatusItem?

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
            self.item = item
        } else if !isShown, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = settings
        func addSwitch(_ title: String, _ keyPath: ReferenceWritableKeyPath<Preferences, Bool>) {
            let item = ActionMenuItem(title) { settings[keyPath: keyPath].toggle() }
            item.state = settings[keyPath: keyPath] ? .on : .off
            menu.addItem(item)
        }
        addSwitch("Music", \.showMusic)
        addSwitch("Files", \.showFiles)
        addSwitch("Window Layouts", \.windowSnapping)
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Settings…", key: ",") { [openSettings] in openSettings() })
        menu.addItem(ActionMenuItem("Hide Menu Bar Icon") { settings.showMenuBarIcon = false })
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem("Quit NotchPal", key: "q") { NSApp.terminate(nil) })
    }

    /// A screen with a notch.
    private static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 3.75, width: 14.5, height: 10.5), xRadius: 2.5, yRadius: 2.5)
            screen.lineWidth = 1.5
            screen.stroke()
            NSBezierPath(roundedRect: NSRect(x: 5.5, y: 3, width: 7, height: 4), xRadius: 1.5, yRadius: 1.5).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
