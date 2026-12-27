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
    private let media = MediaController()
    private lazy var shelf = ShelfStore()
    private lazy var settingsWindow = SettingsWindow(settings: settings)
    private var notch: NotchController?
    private var menuBar: MenuBarItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchController(settings: settings, media: media, shelf: shelf) { [weak self] in
            self?.settingsWindow.show()
        }
        notch = controller
        controller.start()
        Converter.removeLeftovers()
        menuBar = MenuBarItem(settings: settings) { [weak self] in self?.settingsWindow.show() }
        trackMusicSetting()

        // Explain things on first launch and whenever there is no notch to use.
        if !settings.hasLaunchedBefore || !controller.hasNotch {
            settings.hasLaunchedBefore = true
            settingsWindow.show()
        }
    }

    private func trackMusicSetting() {
        let isOn = withObservationTracking { settings.showMusic } onChange: { [weak self] in
            Task { @MainActor in self?.trackMusicSetting() }
        }
        if isOn { media.start() } else { media.stop() }
    }

    /// Opening the app again always leads to Settings, even with the menu bar
    /// icon hidden and no notch in reach.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        media.stop()
        ToolRunner.stopAll()
    }
}
