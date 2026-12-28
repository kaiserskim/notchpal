import AppKit
import NotchPalCore
import Observation
import SwiftUI

/// A sidebar that reaches up to the title bar and one page per feature, like
/// System Settings. The split view is AppKit's, which looks right on every
/// version of macOS.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let settings: Preferences
    private let navigation = SettingsNavigation()
    private let openSetup: () -> Void
    private let focus: PreviousApp
    private var window: NSWindow?

    init(settings: Preferences, focus: PreviousApp, openSetup: @escaping () -> Void) {
        self.focus = focus
        self.settings = settings
        self.openSetup = openSetup
        super.init()
    }

    func show() {
        if window == nil {
            let window = makeWindow()
            self.window = window
            trackTitle()
        }
        focus.remember()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Without giving back the keyboard, for another window of NotchPal to take over.
    func handOver() {
        window?.delegate = nil
        window?.close()
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let sidebarController = NSHostingController(rootView: SettingsSidebar(settings: settings, navigation: navigation))
        let detailController = NSHostingController(rootView: SettingsDetail(settings: settings, navigation: navigation, openSetup: openSetup))
        sidebarController.sizingOptions = []
        detailController.sizingOptions = []
        let sidebar = NSSplitViewItem(sidebarWithViewController: sidebarController)
        sidebar.minimumThickness = Self.sidebarWidth
        sidebar.maximumThickness = Self.sidebarWidth
        sidebar.canCollapse = false
        let detail = NSSplitViewItem(viewController: detailController)
        detail.minimumThickness = Self.width - Self.sidebarWidth
        let split = NSSplitViewController()
        split.splitViewItems = [sidebar, detail]

        let window = NSWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        // Without a toolbar the sidebar would end below the title bar.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Only the height can be changed, as in System Settings.
        let available = (NSScreen.main?.visibleFrame.height ?? 800) - 60
        window.contentMinSize = NSSize(width: Self.width, height: 420)
        window.contentMaxSize = NSSize(width: Self.width, height: 1200)
        window.setContentSize(NSSize(width: Self.width, height: min(690, available)))
        window.center()
        return window
    }

    private static let width: CGFloat = 736
    private static let sidebarWidth: CGFloat = 220

    private func trackTitle() {
        window?.title = withObservationTracking { navigation.page.title } onChange: { [weak self] in
            Task { @MainActor in self?.trackTitle() }
        }
    }

    /// A window that is only hidden would keep checking for the permission.
    func windowWillClose(_ notification: Notification) {
        window = nil
        focus.giveBack()
    }
}

/// Gets the keyboard back when Settings or the guide is closed. Otherwise an app
/// without any window would stay the active one.
@MainActor
final class PreviousApp {
    private var app: NSRunningApplication?

    func remember() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current { app = front }
    }

    func giveBack() {
        if NSApp.isActive, let app, !app.isTerminated {
            NSApp.yieldActivation(to: app)
            app.activate(from: .current)
        }
        app = nil
    }
}

@MainActor
@Observable
final class SettingsNavigation {
    var page = SettingsPage.general
}

enum SettingsPage: CaseIterable, Identifiable {
    case general, music, files, clipboard, notes, windows, levels

    var id: Self { self }

    var title: String {
        switch self {
        case .general: return "General"
        case .music: return "Music"
        case .files: return "Files"
        case .clipboard: return "Clipboard"
        case .notes: return "Notes"
        case .windows: return "Windows"
        case .levels: return "Volume & Brightness"
        }
    }

    var features: [Feature] {
        switch self {
        case .general: return []
        case .music: return [.music]
        case .files: return [.files]
        case .clipboard: return [.clipboard]
        case .notes: return [.notes]
        case .windows: return [.arrangements, .layouts]
        case .levels: return [.levels]
        }
    }

    static let groups: [[SettingsPage]] = [[.general], [.music, .files, .clipboard, .notes, .windows], [.levels]]
}

private struct SettingsSidebar: View {
    let settings: Preferences
    let navigation: SettingsNavigation

    var body: some View {
        List(selection: Binding { navigation.page } set: { navigation.page = $0 ?? navigation.page }) {
            ForEach(SettingsPage.groups, id: \.self) { pages in
                Section {
                    ForEach(pages) { page in
                        let isOn = page.features.isEmpty || page.features.contains { settings[keyPath: $0.isOn] }
                        Label {
                            Text(page.title)
                        } icon: {
                            // Gray while the feature is off.
                            FeatureIcon(symbol: page.features.first?.symbol ?? "gearshape.fill",
                                        color: isOn ? page.features.first?.color ?? .gray : Color(nsColor: .tertiaryLabelColor), size: 20)
                        }
                        .accessibilityLabel(page.title)
                        .accessibilityValue(isOn ? "" : "Off")
                        .tag(page)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct SettingsDetail: View {
    let settings: Preferences
    let navigation: SettingsNavigation
    let openSetup: () -> Void
    private let notch = NotchedScreen.find()?.geometry

    var body: some View {
        Form {
            if notch == nil {
                Label("No notch found. NotchPal needs a MacBook with a notch, with the lid open.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            let isIsland = notch?.kind == .island
            Section { SettingsPreview(page: navigation.page, settings: settings, isIsland: isIsland) }
            switch navigation.page {
            case .general: GeneralPage(settings: settings, openSetup: openSetup)
            case .music: MusicPage(settings: settings, isIsland: isIsland)
            case .files: FilesPage(settings: settings)
            case .clipboard: ClipboardPage(settings: settings)
            case .notes: NotesPage(settings: settings)
            case .windows: WindowsPage(settings: settings)
            case .levels: LevelsPage(settings: settings)
            }
        }
        .formStyle(.grouped)
        // Starts at the top again on every page.
        .id(navigation.page)
    }
}

/// White symbol on a colored square, like in System Settings.
struct FeatureIcon: View {
    let symbol: String
    let color: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.52, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            // macOS names some symbols, and the name is next to it already.
            .accessibilityHidden(true)
    }
}

/// Main switch of a feature.
struct FeatureToggle: View {
    let feature: Feature
    let settings: Preferences

    init(_ feature: Feature, _ settings: Preferences) {
        self.feature = feature
        self.settings = settings
    }

    var body: some View {
        // Built by hand to have the switch in the middle, whatever the version of macOS.
        LabeledContent {
            Toggle(feature.title, isOn: Binding { settings[keyPath: feature.isOn] } set: { isOn in
                withAnimation(.easeInOut(duration: 0.2)) { settings[keyPath: feature.isOn] = isOn }
            })
            .labelsHidden()
            .toggleStyle(.switch)
        } label: {
            HStack(spacing: 11) {
                FeatureIcon(symbol: feature.symbol, color: feature.color, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.title).font(.system(size: 13, weight: .semibold))
                    Text(feature.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }
}
