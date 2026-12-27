import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindow {
    private let settings: Preferences
    private var window: NSWindow?

    init(settings: Preferences) { self.settings = settings }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(settings: settings))
            let window = NSWindow(contentViewController: hosting)
            window.title = "NotchPal"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            // The window has no size until SwiftUI has laid it out.
            window.setContentSize(hosting.view.fittingSize)
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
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
            Section("Windows") {
                Toggle("Show layouts when a window is dragged to the notch", isOn: $settings.windowSnapping)
                LabeledContent("Permission to move windows") {
                    if isTrusted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Allow in System Settings…") { WindowMover.requestAccess() }
                    }
                }
                LabeledContent("Space between windows") {
                    Slider(value: $settings.windowGap, in: 0...24, step: 2).frame(width: 140)
                    Text("\(Int(settings.windowGap)) pt").monospacedDigit().frame(width: 40, alignment: .trailing)
                }
            }
            Section("Notch") {
                Toggle("Open when the pointer rests on the notch", isOn: $settings.openOnHover)
                Toggle("Show the album cover beside the notch while music plays", isOn: $settings.showMusicInNotch)
                Toggle("Open NotchPal at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
            }
            HStack {
                Text("Open NotchPal again to get back to this window.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit NotchPal") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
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
