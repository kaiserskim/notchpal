import Foundation
import Observation

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let defaults = UserDefaults.standard

    var openOnHover: Bool { didSet { defaults.set(openOnHover, forKey: "openOnHover") } }
    var showMusicInNotch: Bool { didSet { defaults.set(showMusicInNotch, forKey: "showMusicInNotch") } }
    var windowSnapping: Bool { didSet { defaults.set(windowSnapping, forKey: "windowSnapping") } }
    var windowGap: Double { didSet { defaults.set(windowGap, forKey: "windowGap") } }
    @ObservationIgnored var hasLaunchedBefore: Bool {
        didSet { defaults.set(hasLaunchedBefore, forKey: "hasLaunchedBefore") }
    }

    init() {
        defaults.register(defaults: ["openOnHover": true, "showMusicInNotch": true, "windowSnapping": true])
        openOnHover = defaults.bool(forKey: "openOnHover")
        showMusicInNotch = defaults.bool(forKey: "showMusicInNotch")
        windowSnapping = defaults.bool(forKey: "windowSnapping")
        windowGap = defaults.double(forKey: "windowGap")
        hasLaunchedBefore = defaults.bool(forKey: "hasLaunchedBefore")
    }
}
