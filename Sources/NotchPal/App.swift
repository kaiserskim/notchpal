import AppKit

@main
@MainActor
enum Main {
    // NSApplication keeps only a weak reference to its delegate.
    private static let delegate = AppDelegate()

    static func main() {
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchController(settings: settings, media: media, shelf: shelf) { [weak self] in
            self?.settingsWindow.show()
        }
        notch = controller
        controller.start()
        media.start()

        // There is no Dock or menu bar icon, so explain things on first launch
        // and whenever there is no notch to click on.
        if !settings.hasLaunchedBefore || !controller.hasNotch {
            settings.hasLaunchedBefore = true
            settingsWindow.show()
        }
    }

    /// Opening the app again is the way back to Settings if the notch is unavailable.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        media.stop()
    }
}
