import Foundation
import NotchPalCore
import Observation

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let defaults = UserDefaults.standard
    private func save(_ value: Any?, _ key: String) { defaults.set(value, forKey: key) }

    // What NotchPal does
    var showMusic: Bool { didSet { save(showMusic, "showMusic") } }
    var showFiles: Bool { didSet { save(showFiles, "showFiles") } }
    var showClipboard: Bool { didSet { save(showClipboard, "showClipboard") } }
    var showNotes: Bool { didSet { save(showNotes, "showNotes") } }
    var showArrangements: Bool { didSet { save(showArrangements, "showArrangements") } }
    var windowSnapping: Bool { didSet { save(windowSnapping, "windowSnapping") } }
    var showLevels: Bool { didSet { save(showLevels, "showLevels") } }

    // The notch
    var openOnHover: Bool { didSet { save(openOnHover, "openOnHover") } }
    /// Seconds the pointer has to rest on the notch.
    var hoverDelay: Double { didSet { save(hoverDelay, "hoverDelay") } }
    /// Nil opens the notch where it was left.
    var openingTab: NotchTab? { didSet { save(openingTab?.rawValue, "openingTab") } }
    var tabOrder: [NotchTab] { didSet { save(tabOrder.map(\.rawValue), "tabOrder") } }
    var haptics: Bool { didSet { save(haptics, "haptics") } }
    var showMenuBarIcon: Bool { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }

    // Music
    var showMusicInNotch: Bool { didSet { save(showMusicInNotch, "showMusicInNotch") } }
    var tintWithArtwork: Bool { didSet { save(tintWithArtwork, "tintWithArtwork") } }

    // Files
    var mergePDFs: Bool { didSet { save(mergePDFs, "mergePDFs") } }
    var mergeByName: Bool { didSet { save(mergeByName, "mergeByName") } }
    var copyTextFromImages: Bool { didSet { save(copyTextFromImages, "copyTextFromImages") } }
    var keepLineBreaks: Bool { didSet { save(keepLineBreaks, "keepLineBreaks") } }
    var saveToDownloads: Bool { didSet { save(saveToDownloads, "saveToDownloads") } }

    // Clipboard
    var clipboardLimit: Int { didSet { save(clipboardLimit, "clipboardLimit") } }
    /// Zero keeps everything until NotchPal quits.
    var clipboardHours: Int { didSet { save(clipboardHours, "clipboardHours") } }
    var clipboardImages: Bool { didSet { save(clipboardImages, "clipboardImages") } }
    var clearClipboardOnLock: Bool { didSet { save(clearClipboardOnLock, "clearClipboardOnLock") } }
    /// On top of the password managers that are always ignored.
    var ignoredApps: [String] { didSet { save(ignoredApps, "ignoredApps") } }

    // Notes
    var noteTextSize: Int { didSet { save(noteTextSize, "noteTextSize") } }
    var noteMonospaced: Bool { didSet { save(noteMonospaced, "noteMonospaced") } }

    // Windows
    var showAllLayouts: Bool { didSet { save(showAllLayouts, "showAllLayouts") } }
    var windowGap: Double { didSet { save(windowGap, "windowGap") } }
    var launchApps: Bool { didSet { save(launchApps, "launchApps") } }

    // Volume and brightness
    var showVolume: Bool { didSet { save(showVolume, "showVolume") } }
    var showBrightness: Bool { didSet { save(showBrightness, "showBrightness") } }
    var replaceSystemLevels: Bool { didSet { save(replaceSystemLevels, "replaceSystemLevels") } }
    var levelAsNumber: Bool { didSet { save(levelAsNumber, "levelAsNumber") } }
    var levelSeconds: Double { didSet { save(levelSeconds, "levelSeconds") } }

    /// Where the notch was left.
    var selectedTab: NotchTab { didSet { save(selectedTab.rawValue, "selectedTab") } }
    @ObservationIgnored var hasFinishedSetup: Bool { didSet { save(hasFinishedSetup, "hasFinishedSetup") } }
    /// Had the Accessibility permission the last time it ran, so that losing it
    /// means that this is a new version.
    @ObservationIgnored var hadAccess: Bool { didSet { save(hadAccess, "hadAccess") } }

    static let clipboardLimits = [10, 25, 50, 100]
    static let clipboardLifetimes = [1, 8, 24, 0]
    static let noteTextSizes = [11, 13, 15]

    /// Without any there is nothing to open the notch for.
    var tabs: [NotchTab] { tabOrder.filter { self[keyPath: Feature($0).isOn] } }

    /// To move windows, and for the volume and brightness keys.
    var needsAccessibility: Bool { windowSnapping || showArrangements || showLevels }

    init() {
        defaults.register(defaults: [
            "showMusic": true, "showFiles": true, "showNotes": true, "showArrangements": true,
            "windowSnapping": true, "showLevels": true,
            "openOnHover": true, "hoverDelay": 0.12, "haptics": true, "showMenuBarIcon": true,
            "showMusicInNotch": true, "tintWithArtwork": true,
            "mergePDFs": true, "copyTextFromImages": true, "keepLineBreaks": true,
            "clipboardLimit": 25, "clipboardHours": 8, "clipboardImages": true, "noteTextSize": 13,
            "showVolume": true, "showBrightness": true, "replaceSystemLevels": true, "levelSeconds": 1.5,
        ])
        let defaults = defaults
        // Values can be edited from outside, so anything with a range is checked.
        func number(_ key: String, _ range: ClosedRange<Double>) -> Double {
            let value = defaults.double(forKey: key)
            return value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : range.lowerBound
        }
        func choice(_ key: String, _ choices: [Int], _ standard: Int) -> Int {
            let value = defaults.integer(forKey: key)
            return choices.contains(value) ? value : standard
        }
        showMusic = defaults.bool(forKey: "showMusic")
        showFiles = defaults.bool(forKey: "showFiles")
        showClipboard = defaults.bool(forKey: "showClipboard")
        showNotes = defaults.bool(forKey: "showNotes")
        showArrangements = defaults.bool(forKey: "showArrangements")
        windowSnapping = defaults.bool(forKey: "windowSnapping")
        showLevels = defaults.bool(forKey: "showLevels")
        openOnHover = defaults.bool(forKey: "openOnHover")
        hoverDelay = number("hoverDelay", 0...1)
        openingTab = defaults.string(forKey: "openingTab").flatMap(NotchTab.init)
        // Tabs added by an update go to the end.
        var order: [NotchTab] = []
        for tab in (defaults.stringArray(forKey: "tabOrder") ?? []).compactMap(NotchTab.init) + NotchTab.allCases
        where !order.contains(tab) { order.append(tab) }
        tabOrder = order
        haptics = defaults.bool(forKey: "haptics")
        showMenuBarIcon = defaults.bool(forKey: "showMenuBarIcon")
        showMusicInNotch = defaults.bool(forKey: "showMusicInNotch")
        tintWithArtwork = defaults.bool(forKey: "tintWithArtwork")
        mergePDFs = defaults.bool(forKey: "mergePDFs")
        mergeByName = defaults.bool(forKey: "mergeByName")
        copyTextFromImages = defaults.bool(forKey: "copyTextFromImages")
        keepLineBreaks = defaults.bool(forKey: "keepLineBreaks")
        saveToDownloads = defaults.bool(forKey: "saveToDownloads")
        clipboardLimit = choice("clipboardLimit", Self.clipboardLimits, 25)
        clipboardHours = choice("clipboardHours", Self.clipboardLifetimes, 8)
        clipboardImages = defaults.bool(forKey: "clipboardImages")
        clearClipboardOnLock = defaults.bool(forKey: "clearClipboardOnLock")
        ignoredApps = defaults.stringArray(forKey: "ignoredApps") ?? []
        noteTextSize = choice("noteTextSize", Self.noteTextSizes, 13)
        noteMonospaced = defaults.bool(forKey: "noteMonospaced")
        showAllLayouts = defaults.bool(forKey: "showAllLayouts")
        windowGap = number("windowGap", 0...24)
        launchApps = defaults.bool(forKey: "launchApps")
        showVolume = defaults.bool(forKey: "showVolume")
        showBrightness = defaults.bool(forKey: "showBrightness")
        replaceSystemLevels = defaults.bool(forKey: "replaceSystemLevels")
        levelAsNumber = defaults.bool(forKey: "levelAsNumber")
        levelSeconds = number("levelSeconds", 1...4)
        selectedTab = defaults.string(forKey: "selectedTab").flatMap(NotchTab.init) ?? .music
        hasFinishedSetup = defaults.bool(forKey: "hasFinishedSetup")
        hadAccess = defaults.bool(forKey: "hadAccess")
    }
}
