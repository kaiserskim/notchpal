import Foundation
import Observation

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let defaults = UserDefaults.standard

    // What NotchPal does
    var showMusic: Bool { didSet { defaults.set(showMusic, forKey: "showMusic") } }
    var showFiles: Bool { didSet { defaults.set(showFiles, forKey: "showFiles") } }

    // How it does it
    var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    var showAllLayouts: Bool { didSet { defaults.set(showAllLayouts, forKey: "showAllLayouts") } }
    var openOnHover: Bool { didSet { defaults.set(openOnHover, forKey: "openOnHover") } }
    var showMusicInNotch: Bool { didSet { defaults.set(showMusicInNotch, forKey: "showMusicInNotch") } }
    var windowSnapping: Bool { didSet { defaults.set(windowSnapping, forKey: "windowSnapping") } }
    var windowGap: Double { didSet { defaults.set(windowGap, forKey: "windowGap") } }
    @ObservationIgnored var hasLaunchedBefore: Bool {
        didSet { defaults.set(hasLaunchedBefore, forKey: "hasLaunchedBefore") }
    }

    /// The notch opens where it was left.
    var selectedTab: NotchTab { didSet { defaults.set(selectedTab.rawValue, forKey: "selectedTab") } }

    /// With both turned off there is nothing to open the notch for.
    var hasNotchContent: Bool { showMusic || showFiles }

    init() {
        defaults.register(defaults: [
            "showMusic": true, "showFiles": true, "windowSnapping": true,
            "showMenuBarIcon": true, "openOnHover": true, "showMusicInNotch": true,
        ])
        showMusic = defaults.bool(forKey: "showMusic")
        showFiles = defaults.bool(forKey: "showFiles")
        showMenuBarIcon = defaults.bool(forKey: "showMenuBarIcon")
        showAllLayouts = defaults.bool(forKey: "showAllLayouts")
        openOnHover = defaults.bool(forKey: "openOnHover")
        showMusicInNotch = defaults.bool(forKey: "showMusicInNotch")
        windowSnapping = defaults.bool(forKey: "windowSnapping")
        windowGap = min(24, max(0, defaults.double(forKey: "windowGap")))
        selectedTab = defaults.string(forKey: "selectedTab").flatMap(NotchTab.init) ?? .music
        hasLaunchedBefore = defaults.bool(forKey: "hasLaunchedBefore")
    }
}
