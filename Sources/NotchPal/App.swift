import AppKit
import NotchPalCore

@main
@MainActor
enum Main {
    // NSApplication keeps only a weak reference to its delegate.
    private static let delegate = AppDelegate()

    static func main() {
        if let helper = ConversionHelper(arguments: CommandLine.arguments) { helper.run() }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Preferences()
    private lazy var features = makeFeatures()
    private lazy var settingsWindow: SettingsWindow = SettingsWindow(settings: settings, focus: focus) { [weak self] in
        self?.settingsWindow.handOver()
        self?.setupWindow?.show()
    }
    private let focus = PreviousApp()
    private var setupWindow: SetupWindow?
    private var notch: NotchController?
    private var menuBar: MenuBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppFolder.prepare()
        NSApp.mainMenu = Self.makeMainMenu()
        let controller = NotchController(features: features) { [weak self] in
            self?.settingsWindow.show()
        }
        notch = controller
        let setupWindow = SetupWindow(settings: settings, notch: controller.model, levels: features.levels, focus: focus)
        self.setupWindow = setupWindow
        controller.start()
        Converter.removeLeftovers()
        menuBar = MenuBarItem(settings: settings) { [weak self] in self?.settingsWindow.show() }
        trackMusicSetting()

        if !controller.hasNotch {
            // Settings says so.
            settingsWindow.show()
        } else if !settings.hasFinishedSetup {
            setupWindow.show()
        } else if settings.needsAccessibility, settings.hadAccess, !WindowMover.isTrusted {
            // Once is enough. After that Settings and the notch say what is missing.
            settings.hadAccess = false
            setupWindow.show(isRenewal: true)
        }
        rememberAccess()
    }

    private func rememberAccess() {
        if WindowMover.isTrusted { settings.hadAccess = true }
    }

    private func makeFeatures() -> Features {
        let status = StatusCenter()
        return Features(
            settings: settings, status: status, media: MediaController(),
            shelf: ShelfStore(settings: settings, status: status),
            clipboard: ClipboardStore(settings: settings, status: status),
            notes: NotesStore(status: status),
            arrangements: ArrangementStore(settings: settings, status: status),
            levels: LevelMonitor(settings: settings))
    }

    /// Never visible, but without it ⌘C, ⌘V and so on do nothing in text fields.
    private static func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        for menu in [NSMenu(title: "NotchPal"), edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    private func trackMusicSetting() {
        let isOn = withObservationTracking { settings.showMusic } onChange: { [weak self] in
            Task { @MainActor in self?.trackMusicSetting() }
        }
        if isOn { features.media.start() } else { features.media.stop() }
    }

    /// Opening the app again always leads to Settings, even with the menu bar
    /// icon hidden and no notch in reach, or back to the guide if that is open.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let setupWindow, setupWindow.isOpen { setupWindow.show() } else { settingsWindow.show() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        rememberAccess()
        features.media.stop()
        features.notes.save()
        ToolRunner.stopAll()
    }
}
