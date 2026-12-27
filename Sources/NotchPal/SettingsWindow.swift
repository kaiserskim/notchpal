import AppKit
import SwiftUI

@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let settings: Preferences
    private var window: NSWindow?

    init(settings: Preferences) {
        self.settings = settings
        super.init()
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(settings: settings))
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "NotchPal Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentMinSize = NSSize(width: 640, height: 420)
            window.setContentSize(NSSize(width: 700, height: 500))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// A window that is only hidden would keep checking for the permission.
    func windowWillClose(_ notification: Notification) { window = nil }
}

/// One page per feature, like System Settings.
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
}

struct SettingsView: View {
    let settings: Preferences
    @State private var page: SettingsPage = .general
    private let hasNotch = NotchedScreen.find() != nil

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding { page } set: { page = $0 ?? page }) { page in
                HStack(spacing: 8) {
                    if let feature = page.features.first {
                        FeatureIcon(symbol: feature.symbol, color: feature.color, size: 20)
                    } else {
                        FeatureIcon(symbol: "gearshape.fill", color: .gray, size: 20)
                    }
                    Text(page.title).lineLimit(1)
                    Spacer(minLength: 0)
                    if !page.features.isEmpty, !page.features.contains(where: { settings[keyPath: $0.isOn] }) {
                        Text("Off").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tag(page)
            }
            .navigationSplitViewColumnWidth(210)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Form {
                if !hasNotch {
                    Label("No notch found. NotchPal needs a MacBook with a notch, with the lid open.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                switch page {
                case .general: GeneralPage(settings: settings)
                case .music: MusicPage(settings: settings)
                case .files: FilesPage(settings: settings)
                case .clipboard: ClipboardPage(settings: settings)
                case .notes: NotesPage(settings: settings)
                case .windows: WindowsPage(settings: settings)
                case .levels: LevelsPage(settings: settings)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(page.title)
        }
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
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24))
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
        Toggle(isOn: Binding { settings[keyPath: feature.isOn] } set: { settings[keyPath: feature.isOn] = $0 }) {
            HStack(spacing: 10) {
                FeatureIcon(symbol: feature.symbol, color: feature.color, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(feature.title)
                    Text(feature.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
