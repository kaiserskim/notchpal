import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct GeneralPage: View {
    @Bindable var settings: Preferences
    let openSetup: () -> Void

    var body: some View {
        if settings.needsAccessibility {
            PermissionSection(text: "Needs permission to move windows and to handle the volume and brightness keys")
        }
        Section("Notch") {
            Picker("Open the notch by", selection: $settings.openOnHover) {
                Text("Pointing at it").tag(true)
                Text("Clicking it").tag(false)
            }
            if settings.openOnHover {
                SliderRow("Delay", value: $settings.hoverDelay, in: 0...1, step: 0.1) { $0 < 0.05 ? "None" : String(format: "%.1f s", $0) }
            }
            Picker("Open it on", selection: $settings.openingTab) {
                Text("The last tab").tag(NotchTab?.none)
                Divider()
                ForEach(settings.tabs) { Text($0.title).tag(NotchTab?.some($0)) }
            }
            Toggle("Haptic feedback", isOn: $settings.haptics)
        }
        Section {
            TabList(settings: settings)
        } header: {
            Text("Tabs")
        } footer: {
            Footnote("Drag to change the order.")
        }
        Section("NotchPal") {
            MenuBarToggle(settings: settings)
            LoginToggle()
            LabeledContent("Setup guide") { Button("Open Guide", action: openSetup) }
            LabeledContent("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") {
                Button("Quit NotchPal") { NSApp.terminate(nil) }
            }
        }
    }
}

struct MenuBarToggle: View {
    @Bindable var settings: Preferences

    var body: some View {
        Toggle(isOn: $settings.showMenuBarIcon) {
            Text("Show in menu bar")
            if !settings.showMenuBarIcon {
                Text("To get to Settings, open NotchPal again or use the gear in the notch.")
            }
        }
    }
}

struct LoginToggle: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Toggle("Open at login", isOn: $launchAtLogin)
            .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
        if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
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

/// The tabs with their switches, in an order that can be changed.
private struct TabList: View {
    let settings: Preferences

    var body: some View {
        List {
            ForEach(settings.tabOrder) { tab in
                let isOn = Feature(tab).isOn
                HStack(spacing: 8) {
                    Image(systemName: tab.symbol).frame(width: 20).accessibilityHidden(true)
                    Text(tab.title)
                    Spacer()
                    Toggle(tab.title, isOn: Binding { settings[keyPath: isOn] } set: { settings[keyPath: isOn] = $0 })
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .frame(height: 22)
                .contextMenu {
                    Button("Move Up") { move(tab, by: -1) }.disabled(tab == settings.tabOrder.first)
                    Button("Move Down") { move(tab, by: 1) }.disabled(tab == settings.tabOrder.last)
                }
            }
            .onMove { settings.tabOrder.move(fromOffsets: $0, toOffset: $1) }
        }
        .listStyle(.plain)
        .scrollDisabled(true)
        .scrollContentBackground(.hidden)
        .frame(height: CGFloat(settings.tabOrder.count) * 30 + 4)
    }

    private func move(_ tab: NotchTab, by offset: Int) {
        guard let index = settings.tabOrder.firstIndex(of: tab), settings.tabOrder.indices.contains(index + offset) else { return }
        settings.tabOrder.swapAt(index, index + offset)
    }
}

struct MusicPage: View {
    @Bindable var settings: Preferences
    let isIsland: Bool

    var body: some View {
        Section { FeatureToggle(.music, settings) }
        if settings.showMusic {
            Section {
                if !isIsland { Toggle("Show the album cover beside the notch", isOn: $settings.showMusicInNotch) }
                Toggle("Tint the notch with the colors of the album", isOn: $settings.tintWithArtwork)
            } footer: {
                if isIsland { Footnote("On this Mac, macOS shows what is playing in the Dynamic Island itself.") }
            }
        }
    }
}

struct FilesPage: View {
    @Bindable var settings: Preferences

    var body: some View {
        Section { FeatureToggle(.files, settings) }
        if settings.showFiles {
            Section {
                Picker("Save new files", selection: $settings.saveToDownloads) {
                    Text("Next to the original").tag(false)
                    Text("In Downloads").tag(true)
                }
            }
            Section {
                Toggle(isOn: $settings.mergePDFs) {
                    Text("Merge PDFs")
                    Text("With two or more PDFs on the shelf")
                }
                if settings.mergePDFs {
                    Picker("Put them in order", selection: $settings.mergeByName) {
                        Text("As on the shelf").tag(false)
                        Text("By name").tag(true)
                    }
                }
            }
            Section {
                Toggle(isOn: $settings.copyTextFromImages) {
                    Text("Copy text from images")
                    Text("Recognized on this Mac")
                }
                if settings.copyTextFromImages { Toggle("Keep line breaks", isOn: $settings.keepLineBreaks) }
            }
        }
    }
}

struct ClipboardPage: View {
    @Bindable var settings: Preferences

    var body: some View {
        Section {
            FeatureToggle(.clipboard, settings)
        } footer: {
            Footnote("Kept in memory only and gone when NotchPal quits. Passwords and anything else apps mark as private are skipped.")
        }
        if settings.showClipboard {
            PermissionSection(text: "Needs permission to read the clipboard",
                              hint: "Set NotchPal to Allow in System Settings › Privacy & Security › Paste from Other Apps.",
                              isAllowed: { ClipboardAccess.current == .allowed }, request: { ClipboardAccess.request() })
            Section {
                Picker("Remember", selection: $settings.clipboardLimit) {
                    ForEach(Preferences.clipboardLimits, id: \.self) { Text("\($0) items").tag($0) }
                }
                Picker("Forget them", selection: $settings.clipboardHours) {
                    ForEach(Preferences.clipboardLifetimes, id: \.self) { hours in
                        Text(hours == 0 ? "When NotchPal quits" : hours == 1 ? "After 1 hour" : "After \(hours) hours").tag(hours)
                    }
                }
                Toggle("Forget everything when the screen locks", isOn: $settings.clearClipboardOnLock)
                Toggle("Include images", isOn: $settings.clipboardImages)
            }
            Section {
                ForEach(settings.ignoredApps, id: \.self) { identifier in
                    let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
                    LabeledContent {
                        Button { settings.ignoredApps.removeAll { $0 == identifier } } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Stop ignoring this app")
                    } label: {
                        HStack {
                            AppIcon(identifier: identifier).frame(width: 18, height: 18)
                            Text(url?.deletingPathExtension().lastPathComponent ?? identifier)
                        }
                    }
                }
                Button("Add App…", action: addApp)
            } header: {
                Text("Never remember what is copied in")
            } footer: {
                Footnote("Password managers are always left out.")
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for identifier in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !settings.ignoredApps.contains(identifier) {
            settings.ignoredApps.append(identifier)
        }
    }
}

struct NotesPage: View {
    @Bindable var settings: Preferences

    var body: some View {
        Section {
            FeatureToggle(.notes, settings)
        } footer: {
            Footnote("Notes stay on this Mac, in a file only you can read.")
        }
        if settings.showNotes {
            Section {
                Picker("Text size", selection: $settings.noteTextSize) {
                    ForEach(Array(zip(Preferences.noteTextSizes, ["Small", "Medium", "Large"])), id: \.0) { Text($1).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Use a fixed-width font", isOn: $settings.noteMonospaced)
            }
        }
    }
}

struct WindowsPage: View {
    @Bindable var settings: Preferences

    var body: some View {
        if settings.showArrangements || settings.windowSnapping {
            PermissionSection(text: "Needs permission to move windows")
        }
        Section {
            FeatureToggle(.arrangements, settings)
            if settings.showArrangements { Toggle("Open apps that are not running", isOn: $settings.launchApps) }
        }
        Section {
            FeatureToggle(.layouts, settings)
            if settings.windowSnapping {
                Toggle("Show more layouts", isOn: $settings.showAllLayouts)
                SliderRow("Space between windows", value: $settings.windowGap, in: 0...24, step: 1) { "\(Int($0)) pt" }
            }
        }
    }
}

struct LevelsPage: View {
    @Bindable var settings: Preferences

    var body: some View {
        Section { FeatureToggle(.levels, settings) }
        if settings.showLevels {
            PermissionSection(text: "Needs permission to handle the volume and brightness keys")
            Section {
                Toggle("Volume", isOn: $settings.showVolume)
                Toggle("Brightness", isOn: $settings.showBrightness)
            }
            Section {
                Toggle(isOn: $settings.replaceSystemLevels) {
                    Text("Replace the display of macOS")
                    Text("Otherwise both are shown")
                }
                Picker("Show the level as", selection: $settings.levelAsNumber) {
                    Text("Bar").tag(false)
                    Text("Number").tag(true)
                }
                .pickerStyle(.segmented)
                SliderRow("Show it for", value: $settings.levelSeconds, in: 1...4, step: 0.5) { String(format: "%.1f s", $0) }
            }
        }
    }
}

/// Explains the section above it.
struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Asks for a permission as long as it is missing.
private struct PermissionSection: View {
    private let text: String
    private let hint: String
    private let isAllowed: () -> Bool
    private let request: () -> Void
    @State private var isShown: Bool
    @State private var hasAsked = false
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// For Accessibility.
    init(text: String) {
        self.init(text: text, hint: "Turn on NotchPal in System Settings › Privacy & Security › Accessibility.",
                  isAllowed: { WindowMover.isTrusted }, request: { WindowMover.requestAccess() })
    }

    init(text: String, hint: String, isAllowed: @escaping () -> Bool, request: @escaping () -> Void) {
        self.text = text
        self.hint = hint
        self.isAllowed = isAllowed
        self.request = request
        _isShown = State(initialValue: !isAllowed())
    }

    var body: some View {
        // There is no public notification for permissions changing.
        if isShown {
            Section {
                LabeledContent {
                    Button("Allow…") {
                        hasAsked = true
                        request()
                    }
                } label: {
                    Label {
                        Text(text)
                        if hasAsked { Text(hint) }
                    } icon: {
                        Image(systemName: "lock.fill").accessibilityHidden(true)
                    }
                }
            }
            .onReceive(refresh) { _ in isShown = !isAllowed() }
        }
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.format = format
    }

    var body: some View {
        LabeledContent(title) {
            // Steps are rounded here, because the slider would draw a mark for each.
            Slider(value: Binding { value } set: { value = ($0 / step).rounded() * step }, in: range).frame(width: 130)
                .accessibilityLabel(title)
            Text(format(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
        }
    }
}
