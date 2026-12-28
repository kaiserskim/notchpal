import AppKit
import NotchPalCore
import Observation
import SwiftUI

enum SetupStep: CaseIterable {
    case welcome, features, access, trial
}

/// Things to try at the end, which also shows that they work on this Mac.
enum Trial: CaseIterable {
    case open, arrange, levels
}

/// Where the guide is, and what it waits for.
@MainActor
@Observable
final class SetupModel {
    let settings: Preferences
    let notch: NotchModel
    let levels: LevelMonitor
    /// Only about the permission, which macOS takes away with every update.
    let isRenewal: Bool

    private(set) var step: SetupStep
    private(set) var steps: [SetupStep] = []
    private(set) var isTrusted = AppControl.isTrusted
    /// Allowed for some apps only.
    private(set) var isLimited = AppControl.isLimited
    private(set) var clipboard = ClipboardAccess.current
    private(set) var tried: Set<Trial> = []
    /// Called when a permission that was asked for here has been given.
    @ObservationIgnored var onAllowed: () -> Void = {}
    @ObservationIgnored private var hasAsked = false

    init(settings: Preferences, notch: NotchModel, levels: LevelMonitor, isRenewal: Bool) {
        self.settings = settings
        self.notch = notch
        self.levels = levels
        self.isRenewal = isRenewal
        step = isRenewal ? .access : .welcome
        updateSteps()
    }

    var asksForClipboard: Bool { settings.showClipboard && clipboard != .allowed }
    var isAllowed: Bool { (isTrusted || !settings.needsAccessibility) && !asksForClipboard }

    var trials: [Trial] {
        Trial.allCases.filter { trial in
            switch trial {
            case .open: return !settings.tabs.isEmpty
            case .arrange: return settings.windowSnapping && isTrusted
            case .levels: return settings.showLevels
            }
        }
    }

    private func updateSteps() {
        steps = isRenewal ? [.access] : SetupStep.allCases.filter { $0 != .access || settings.needsAccessibility || asksForClipboard }
    }

    var isLast: Bool { step == steps.last }

    func move(by offset: Int) {
        // Not later, or the step about permissions could disappear while it is on show.
        if step == .welcome || step == .features { updateSteps() }
        guard let index = steps.firstIndex(of: step), steps.indices.contains(index + offset) else { return }
        step = steps[index + offset]
    }

    func allowAccessibility() {
        hasAsked = true
        AppControl.request()
    }

    func allowClipboard() {
        hasAsked = true
        ClipboardAccess.request()
        refresh()
    }

    /// There is no notification for either permission.
    func refresh() {
        let wasAllowed = isAllowed
        withAnimation {
            if isTrusted != AppControl.isTrusted { isTrusted = AppControl.isTrusted }
            if isLimited != AppControl.isLimited { isLimited = AppControl.isLimited }
            if clipboard != ClipboardAccess.current { clipboard = ClipboardAccess.current }
        }
        if isAllowed, !wasAllowed, hasAsked, step == .access { onAllowed() }
    }

    func didTry(_ trial: Trial) {
        if step == .trial { tried.insert(trial) }
    }
}

/// Guides through the features and the permissions they need.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    private let settings: Preferences
    private let notch: NotchModel
    private let levels: LevelMonitor
    private let focus: PreviousApp
    private var window: NSWindow?

    init(settings: Preferences, notch: NotchModel, levels: LevelMonitor, focus: PreviousApp) {
        self.focus = focus
        self.settings = settings
        self.notch = notch
        self.levels = levels
        super.init()
    }

    var isOpen: Bool { window != nil }

    func show(isRenewal: Bool = false) {
        let window = window ?? makeWindow(isRenewal: isRenewal)
        self.window = window
        focus.remember()
        bringToFront(window)
    }

    private func bringToFront(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // macOS may not let an app come to the front by itself, but its window can.
        window.orderFrontRegardless()
    }

    private func makeWindow(isRenewal: Bool) -> NSWindow {
        let model = SetupModel(settings: settings, notch: notch, levels: levels, isRenewal: isRenewal)
        let controller = NSHostingController(rootView: SetupView(model: model) { [weak self] in self?.window?.close() })
        controller.sizingOptions = []
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = "Set Up NotchPal"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        // With the largest text there is not much room below the menu bar.
        let available = (NSScreen.main?.visibleFrame.height ?? 800) - 40
        window.setContentSize(NSSize(width: 580, height: min(610, available)))
        window.center()
        model.onAllowed = { [weak self, weak window] in
            if let self, let window { self.bringToFront(window) }
        }
        return window
    }

    /// Closing it early counts as well. It can be opened again in Settings.
    func windowWillClose(_ notification: Notification) {
        settings.hasFinishedSetup = true
        window = nil
        focus.giveBack()
    }
}

private struct SetupView: View {
    let model: SetupModel
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var goesForward = true

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.step {
                case .welcome: WelcomeStep(settings: model.settings, isIsland: model.notch.kind == .island)
                case .features: FeaturesStep(settings: model.settings)
                case .access: AccessStep(model: model)
                case .trial: TrialStep(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .id(model.step)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .move(edge: goesForward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: goesForward ? .leading : .trailing).combined(with: .opacity)))
            Divider()
            footer
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                model.refresh()
            }
        }
        .onChange(of: model.notch.mode) { _, mode in
            withAnimation {
                if mode == .open { model.didTry(.open) }
                if mode == .windows { model.didTry(.arrange) }
            }
        }
        .onChange(of: model.levels.level) { _, level in
            if level != nil { withAnimation { model.didTry(.levels) } }
        }
    }

    private var footer: some View {
        ZStack {
            if model.steps.count > 1 { StepDots(count: model.steps.count, index: model.steps.firstIndex(of: model.step) ?? 0) }
            HStack {
                if model.step != model.steps.first { Button("Back") { move(-1) } }
                Spacer()
                if model.step == .access, !model.isAllowed {
                    Button("Not Now") { next() }
                } else {
                    Button(model.isLast ? "Done" : model.step == .welcome ? "Get Started" : "Continue") { next() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .frame(height: 62)
    }

    private func next() {
        if model.isLast { close() } else { move(1) }
    }

    private func move(_ offset: Int) {
        // The old step leaves in the direction it had when it was drawn last.
        goesForward = offset > 0
        Task { withAnimation(.easeInOut(duration: 0.28)) { model.move(by: offset) } }
    }
}

private struct StepDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { dot in
                Capsule().fill(dot == index ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: dot == index ? 18 : 7, height: 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(index + 1) of \(count)")
    }
}

/// What a step is about, on top of it.
private struct StepHeader: View {
    var symbol: String?
    var color = Color.accentColor
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 6) {
            if let symbol { FeatureIcon(symbol: symbol, color: color, size: 46).padding(.bottom, 6) }
            Text(title).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 440)
        .padding(.top, 10)
    }
}

/// A feature or permission with what it does.
private struct SetupRow<Trailing: View>: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        LabeledContent {
            trailing
        } label: {
            HStack(spacing: 11) {
                FeatureIcon(symbol: symbol, color: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct Checkmark: View {
    let label: String

    var body: some View {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(.white, .green)
            .transition(.scale.combined(with: .opacity))
            .accessibilityLabel(label)
    }
}

// MARK: Steps

private struct WelcomeStep: View {
    let settings: Preferences
    let isIsland: Bool

    var body: some View {
        VStack(spacing: 18) {
            SettingsPreview(page: .general, settings: settings, isIsland: isIsland).padding(.horizontal, 32)
            StepHeader(title: "Welcome to NotchPal", text: "Music, files, notes and your windows, right in the notch.")
            VStack(alignment: .leading, spacing: 16) {
                point("hand.point.up.left.fill", .blue, "Out of your way", "Nothing is in the way until you point at the notch.")
                point("switch.2", .indigo, "Only what you want", "Pick your features now, and change your mind at any time.")
                point("lock.fill", .green, "Stays on your Mac", "NotchPal never goes online, and there is no account.")
            }
            .padding(.top, 4)
        }
        .padding(.top, 8)
    }

    private func point(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(color).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }
}

private struct FeaturesStep: View {
    let settings: Preferences

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(title: "What should it do?", text: "Turn on what you want. All of this is in Settings too.")
            Form {
                Section { ForEach(Feature.allCases) { FeatureToggle($0, settings) } }
            }
            .formStyle(.grouped)
        }
    }
}

private struct AccessStep: View {
    let model: SetupModel

    var body: some View {
        let settings = model.settings
        VStack(spacing: 0) {
            StepHeader(symbol: model.isAllowed ? "checkmark" : "hand.raised.fill", color: model.isAllowed ? .green : .blue, title: title, text: text)
            Form {
                if settings.needsAccessibility {
                    Section {
                        if settings.windowSnapping || settings.showArrangements {
                            SetupRow(symbol: Feature.layouts.symbol, color: Feature.layouts.color, title: "Windows",
                                     detail: "Move them to where you drop them, or back to where they were") { status }
                        }
                        if settings.showLevels {
                            SetupRow(symbol: Feature.levels.symbol, color: Feature.levels.color, title: "Volume and brightness keys",
                                     detail: "Show the level in the notch, instead of what macOS shows") { status }
                        }
                    }
                    if !model.isTrusted {
                        Section {
                            instruction(1, Text("Click Allow")) {
                                Button("Allow…") { model.allowAccessibility() }
                                    .buttonStyle(.borderedProminent)
                                    .keyboardShortcut(.defaultAction)
                            }
                            if AppControl.isAddedByHand {
                                instruction(2, Text("Click **+** below the list and choose **NotchPal**")) { EmptyView() }
                                instruction(3, Text("Choose **Override System Protections** and confirm")) { EmptyView() }
                            } else {
                                instruction(2, Text("Choose **Open System Settings**")) { EmptyView() }
                                instruction(3, Text("Turn on **NotchPal** in the list")) { EmptyView() }
                            }
                        } footer: {
                            Footnote(AppControl.isAddedByHand ? Self.warning
                                : "This page updates by itself once it is on. macOS calls this permission \(AppControl.paneName). NotchPal never sees what you type.")
                        }
                    } else if model.isLimited {
                        Section {} footer: {
                            Footnote("You allowed NotchPal for some apps. It leaves windows of other apps alone, and macOS may go on showing the volume and brightness itself. You can change that in System Settings › Privacy & Security › \(AppControl.paneName).")
                        }
                    }
                }
                if settings.showClipboard, model.asksForClipboard {
                    Section {
                        SetupRow(symbol: Feature.clipboard.symbol, color: Feature.clipboard.color, title: "Clipboard",
                                 detail: model.clipboard == .blocked ? "Set NotchPal to Allow in Paste from Other Apps" : "Remember what you copy in other apps") {
                            Button("Allow…") { model.allowClipboard() }.accessibilityLabel("Allow clipboard access")
                        }
                    }
                }
                if settings.showFiles, !model.isRenewal {
                    Section {} footer: {
                        Footnote("macOS may ask about a folder, or about Pages, Numbers and Keynote, when you first use NotchPal with them. You can allow that then.")
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    /// macOS puts it in strong words, so say what it is for.
    private static let warning = """
        This page updates by itself once it is done. Not behind the +? Pick NotchPal in your Applications folder. \
        macOS warns you, because this permission allows a lot more than NotchPal does with it: move windows, and handle the volume and \
        brightness keys. It never sees what you type. Choose Apps works too, but only for windows of those apps.
        """

    private var title: String {
        if model.isAllowed { return "All set" }
        return model.isRenewal ? "Allow NotchPal again" : "Give NotchPal permission"
    }

    private var text: String {
        if model.isAllowed { return "NotchPal has everything it needs." }
        return model.isRenewal ? "This is a new version, so macOS wants you to allow it once more." : "Some of what you picked needs your permission first."
    }

    @ViewBuilder private var status: some View {
        if model.isTrusted { Checkmark(label: "Allowed") }
    }

    private func instruction(_ number: Int, _ text: Text, @ViewBuilder trailing: () -> some View) -> some View {
        LabeledContent {
            trailing()
        } label: {
            HStack(spacing: 11) {
                Text("\(number)").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .frame(width: 22, height: 22).background(.quaternary, in: Circle()).frame(width: 30)
                text
            }
        }
    }
}

private struct TrialStep: View {
    let model: SetupModel

    var body: some View {
        let isDone = model.tried.isSuperset(of: model.trials)
        VStack(spacing: 0) {
            StepHeader(symbol: isDone ? "checkmark" : "sparkles", color: isDone ? .green : .purple, title: isDone ? "You are all set" : "Try it out",
                       text: isDone ? "Everything works. Enjoy NotchPal!" : "See that it works on your Mac. Each one gets a check mark.")
            Form {
                if !model.trials.isEmpty {
                    Section {
                        ForEach(model.trials, id: \.self) { trial in
                            let row = description(of: trial)
                            SetupRow(symbol: row.symbol, color: row.color, title: row.title, detail: row.detail) {
                                if model.tried.contains(trial) {
                                    Checkmark(label: "Works")
                                } else {
                                    Image(systemName: "circle").font(.system(size: 18)).foregroundStyle(.tertiary).accessibilityLabel("Not tried yet")
                                }
                            }
                        }
                    }
                }
                Section {
                    LoginToggle()
                    MenuBarToggle(settings: model.settings)
                } footer: {
                    Footnote("This guide is in Settings › General, if you want to see it again.")
                }
            }
            .formStyle(.grouped)
        }
    }

    private func description(of trial: Trial) -> (symbol: String, color: Color, title: String, detail: String) {
        let name = model.notch.kind == .island ? "Dynamic Island" : "notch"
        switch trial {
        case .open: return ("menubar.rectangle", .blue, model.settings.openOnHover ? "Point at the \(name)" : "Click the \(name)", "It opens, and closes when you move away")
        case .arrange: return (Feature.layouts.symbol, Feature.layouts.color, "Drag a window up to the \(name)", "Any window of another app, then drop it on a layout")
        case .levels: return (Feature.levels.symbol, Feature.levels.color, "Press a volume key", "The level shows at the \(name)")
        }
    }
}
