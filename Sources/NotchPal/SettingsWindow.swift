import AppKit
import ServiceManagement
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
            let window = NSWindow(contentViewController: hosting)
            window.title = "NotchPal Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            // The window has no size until SwiftUI has laid it out.
            window.setContentSize(hosting.view.fittingSize)
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// A window that is only hidden would keep checking for the permission.
    func windowWillClose(_ notification: Notification) { window = nil }
}

struct SettingsView: View {
    @Bindable var settings: Preferences
    @State private var isTrusted = WindowMover.isTrusted
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    private let hasNotch = NotchedScreen.find() != nil
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            if !hasNotch {
                Label("No notch found. NotchPal needs a MacBook with a notch, with the lid open.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Section {
                FeatureToggle("Music", "Control what is playing", "music.note", .pink, isOn: $settings.showMusic)
                if settings.showMusic {
                    Toggle("Show the album cover beside the notch", isOn: $settings.showMusicInNotch)
                }
            }
            Section {
                FeatureToggle("Files", "Drop files on the notch to keep, convert or move them", "tray.full.fill", .blue,
                              isOn: $settings.showFiles)
            }
            Section {
                FeatureToggle("Window Layouts", "Drag a window to the notch to arrange it", "rectangle.split.2x1.fill", .indigo,
                              isOn: $settings.windowSnapping)
                if settings.windowSnapping {
                    if !isTrusted {
                        LabeledContent("Needs permission to move windows") {
                            Button("Allow…") { WindowMover.requestAccess() }
                        }
                    }
                    Toggle("Show more layouts", isOn: $settings.showAllLayouts)
                    LabeledContent("Space between windows") {
                        Slider(value: $settings.windowGap, in: 0...24).frame(width: 130)
                        Text("\(Int(settings.windowGap)) pt")
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                    }
                }
            }
            Section {
                Picker("Open the notch by", selection: $settings.openOnHover) {
                    Text("Pointing at it").tag(true)
                    Text("Clicking it").tag(false)
                }
                Toggle(isOn: $settings.showMenuBarIcon) {
                    Text("Show in menu bar")
                    if !settings.showMenuBarIcon {
                        Text("To get back here, open NotchPal again or use the gear in the notch.")
                    }
                }
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
            }
            HStack {
                Text("NotchPal \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit NotchPal") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        // There is no notification for this permission changing.
        .onReceive(refresh) { _ in isTrusted = WindowMover.isTrusted }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        guard enabled != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
            launchAtLogin = !enabled
        }
    }
}

/// Main switch of a feature, with an icon like the ones in System Settings.
private struct FeatureToggle: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color
    @Binding var isOn: Bool

    init(_ title: String, _ detail: String, _ symbol: String, _ color: Color, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.color = color
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
