import AppKit
import ApplicationServices
import NotchPalCore

struct WindowInfo {
    let id: CGWindowID
    let pid: pid_t
    /// Top-left origin, as used by both the window server and Accessibility.
    let frame: CGRect
}

/// Finds windows through the window server, which needs no permission, and moves
/// them through the Accessibility API, which does.
@MainActor
final class WindowMover {
    /// Frames from before a window was snapped, and the size it was snapped to.
    private var originalFrames: [CGWindowID: CGRect] = [:]
    private var snappedSizes: [CGWindowID: CGSize] = [:]

    init() {
        // Do not hang for long if an app is not responding.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Asks for the permission, and makes sure that something happens. macOS does
    /// not ask again if it already has an entry for this app, even if that is for
    /// an earlier build, which looks allowed in System Settings but is not.
    static func requestAccess() {
        guard !isTrusted, requestTask == nil else { return }
        requestTask = Task {
            defer { requestTask = nil }
            await removeOldEntry()
            // The literal value of kAXTrustedCheckOptionPrompt.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            try? await Task.sleep(for: .seconds(1))
            let isAsking = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.accessibility.universalAccessAuthWarn" }
            if !isTrusted, !isAsking, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
    }
    private static var requestTask: Task<Void, Never>?

    /// Only takes a permission away, and only from this app.
    private static func removeOldEntry() async {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", identifier]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in continuation.resume() }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume()
            }
        }
    }

    /// Height of the screen that defines the global coordinate origin.
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    // MARK: Lookup

    /// Normal windows of other apps at a point in AppKit coordinates. More than
    /// the one in front, because some apps cover the screen with invisible ones.
    func windows(at location: CGPoint) -> [WindowInfo] {
        let point = ScreenSpace.flip(location, primaryHeight: Self.primaryHeight)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let entries = list as? [[String: Any]] ?? []
        return Array(entries.lazy.compactMap { entry -> WindowInfo? in
            // Layer 0 is where document windows live; menus, the Dock etc. are elsewhere.
            guard (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let info = Self.info(entry), info.frame.contains(point),
                  info.pid != ProcessInfo.processInfo.processIdentifier else { return nil }
            return info
        }.prefix(6))
    }

    /// Which of these is being dragged. Things attached to a window move along
    /// with it, but are smaller.
    func movedWindow(among windows: [WindowInfo]) -> WindowInfo? {
        windows.filter { window in
            currentInfo(of: window).map { WindowMotion.classify(from: window.frame, to: $0.frame) == .moved } ?? false
        }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    func currentInfo(of window: WindowInfo) -> WindowInfo? {
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], window.id)
        let entries = list as? [[String: Any]] ?? []
        return entries.lazy.compactMap(Self.info).first { $0.id == window.id }
    }

    private static func info(_ entry: [String: Any]) -> WindowInfo? {
        guard let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let bounds = entry[kCGWindowBounds as String] as? [String: Any],
              let x = (bounds["X"] as? NSNumber)?.doubleValue, let y = (bounds["Y"] as? NSNumber)?.doubleValue,
              let width = (bounds["Width"] as? NSNumber)?.doubleValue,
              let height = (bounds["Height"] as? NSNumber)?.doubleValue else { return nil }
        return WindowInfo(id: id, pid: pid, frame: CGRect(x: x, y: y, width: width, height: height))
    }

    // MARK: Moving

    func canRestore(_ window: WindowInfo) -> Bool { originalFrames[window.id] != nil }
    func restoreFrame(for window: WindowInfo) -> CGRect? { originalFrames[window.id] }

    func move(_ window: WindowInfo, to target: CGRect, within visible: CGRect, isRestore: Bool) {
        if isRestore {
            originalFrames[window.id] = nil
        } else if !isStillSnapped(window) {
            originalFrames[window.id] = window.frame
        }
        Task {
            // Let the app finish handling the end of the drag first.
            try? await Task.sleep(for: .milliseconds(60))
            guard let element = axWindow(for: window) else { return }
            let result = Self.apply(target, to: element, pid: window.pid, visible: visible)
            snappedSizes[window.id] = result?.size
            // macOS may run its own edge tiling on the same drop. Have the last word.
            try? await Task.sleep(for: .milliseconds(350))
            if let result, let now = Self.frame(of: element), !Self.matches(result, now) {
                _ = Self.apply(target, to: element, pid: window.pid, visible: visible)
            }
        }
    }

    /// Snapping from one layout to the next keeps the original frame. Once the
    /// user resizes the window by hand, that size becomes the one to go back to.
    private func isStillSnapped(_ window: WindowInfo) -> Bool {
        guard originalFrames[window.id] != nil, let size = snappedSizes[window.id] else { return false }
        return abs(size.width - window.frame.width) <= 2 && abs(size.height - window.frame.height) <= 2
    }

    private func axWindow(for window: WindowInfo) -> AXUIElement? {
        guard let frame = currentInfo(of: window)?.frame else { return nil }
        // There is no public API from a window number to an AX element, so match by frame.
        return Self.elements(of: window.pid).first { element in
            Self.frame(of: element).map { Self.matches($0, frame) } ?? false
        }
    }

    /// Returns the frame the window ended up with.
    private nonisolated static func apply(_ target: CGRect, to element: AXUIElement, pid: pid_t, visible: CGRect) -> CGRect? {
        // Apps animate (and mangle) frame changes while this is on.
        let app = AXUIElementCreateApplication(pid)
        let enhancedUI = "AXEnhancedUserInterface" as CFString
        var value: CFTypeRef?
        let wasEnhanced = AXUIElementCopyAttributeValue(app, enhancedUI, &value) == .success && (value as? Bool) == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhancedUI, kCFBooleanFalse) }
        defer { if wasEnhanced { AXUIElementSetAttributeValue(app, enhancedUI, kCFBooleanTrue) } }

        // Size is set twice because it is limited by the screen the window is on
        // before the move, and by the space below it.
        setSize(target.size, of: element)
        setPosition(target.origin, of: element)
        setSize(target.size, of: element)
        guard let actual = frame(of: element) else { return nil }
        let origin = SnapLayout.keepOnScreen(origin: target.origin, actualSize: actual.size, visible: visible)
        if origin != actual.origin { setPosition(origin, of: element) }
        return frame(of: element)
    }

    private nonisolated static func elements(of pid: pid_t) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success
        else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private nonisolated static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2
            && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    private nonisolated static func frame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, CFGetTypeID(positionValue) == AXValueGetTypeID(),
              let sizeValue, CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    private nonisolated static func setPosition(_ point: CGPoint, of element: AXUIElement) {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
    }

    private nonisolated static func setSize(_ size: CGSize, of element: AXUIElement) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
    }
}

// MARK: Arrangements

extension WindowMover {
    struct Display: Sendable {
        let id: String
        /// Top-left origin, like windows.
        let frame: CGRect
        let visible: CGRect
    }

    static func displays() -> [Display] {
        NSScreen.screens.map { screen in
            let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            // Stays the same when displays are unplugged and plugged in again.
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
            return Display(id: uuid.flatMap { CFUUIDCreateString(nil, $0) as String? } ?? "",
                           frame: ScreenSpace.flip(screen.frame, primaryHeight: primaryHeight),
                           visible: ScreenSpace.flip(screen.visibleFrame, primaryHeight: primaryHeight))
        }
    }

    /// Windows on screen right now, front to back, with the names of their apps.
    static func currentWindows() -> [(name: String, window: WindowArrangement.Window)] {
        let displays = displays()
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        var apps: [pid_t: NSRunningApplication?] = [:]
        return (list as? [[String: Any]] ?? []).compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let info = info(entry), info.pid != ProcessInfo.processInfo.processIdentifier,
                  // Smaller ones are not documents but helpers of some kind.
                  info.frame.width >= 100, info.frame.height >= 80 else { return nil }
            let app = apps[info.pid] ?? NSRunningApplication(processIdentifier: info.pid)
            apps[info.pid] = .some(app)
            guard let app, app.activationPolicy == .regular, let identifier = app.bundleIdentifier,
                  let display = display(showing: info.frame, displays) else { return nil }
            return (app.localizedName ?? identifier,
                    WindowArrangement.Window(app: identifier, display: display.id, frame: info.frame, in: display.visible))
        }
    }

    private static func display(showing frame: CGRect, _ displays: [Display]) -> Display? {
        func area(_ display: Display) -> CGFloat {
            let shared = display.frame.intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return displays.max { area($0) < area($1) }.flatMap { area($0) > 0 ? $0 : nil }
    }

    struct ArrangementResult: Sendable {
        var moved = 0
        /// Apps that were not running or had no window.
        var missing: [String] = []
    }

    static func apply(_ arrangement: WindowArrangement, launchingApps: Bool) async -> ArrangementResult {
        let displays = displays()
        guard let main = displays.first else { return ArrangementResult() }
        var result = ArrangementResult()
        var identifiers: [String] = []
        for window in arrangement.windows where !identifiers.contains(window.app) { identifiers.append(window.app) }
        // From back to front, so that the order is right in the end.
        for identifier in identifiers.reversed() {
            let targets = arrangement.windows.filter { $0.app == identifier }.map { window in
                let display = displays.first { $0.id == window.display } ?? main
                return (frame: window.frame(in: display.visible), visible: display.visible)
            }
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
            var app = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first
            let isLaunching = app == nil && launchingApps
            if isLaunching, let url {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                app = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            }
            var moved = 0
            if let app {
                if app.isHidden { app.unhide() }
                let pid = app.processIdentifier
                // Off the main thread, because every app gets a second to answer.
                moved = await Task.detached(priority: .userInitiated) {
                    await arrange(pid: pid, targets: targets, patience: isLaunching ? 10 : 0)
                }.value
            }
            result.moved += moved
            if moved == 0 {
                result.missing.append(app?.localizedName ?? url?.deletingPathExtension().lastPathComponent ?? identifier)
            }
        }
        return result
    }

    /// Returns how many windows were put in place.
    private nonisolated static func arrange(pid: pid_t, targets: [(frame: CGRect, visible: CGRect)], patience: Int) async -> Int {
        var windows: [(element: AXUIElement, frame: CGRect, isMinimized: Bool)] = []
        for attempt in 0...(patience * 2) {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(500)) }
            windows = elements(of: pid).compactMap { element in
                var value: CFTypeRef?
                AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value)
                guard value as? String == kAXStandardWindowSubrole as String, let frame = frame(of: element) else { return nil }
                value = nil
                AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &value)
                return (element, frame, value as? Bool == true)
            }
            if !windows.isEmpty { break }
        }
        // Windows in the Dock are only taken out if there are not enough others.
        let open = windows.filter { !$0.isMinimized }
        let used = open.count >= targets.count ? open : open + windows.filter(\.isMinimized).prefix(targets.count - open.count)
        var moved = 0
        for pair in WindowArrangement.match(used.map(\.frame), to: targets.map(\.frame)).sorted(by: { $0.target > $1.target }) {
            let window = used[pair.window], target = targets[pair.target]
            if window.isMinimized { AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            if apply(target.frame, to: window.element, pid: pid, visible: target.visible) != nil { moved += 1 }
            AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        }
        return moved
    }
}

/// Translucent outline showing where the window will land.
@MainActor
final class SnapPreview {
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.borderWidth = 2
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
        panel.contentView = view
    }

    /// `frame` is in AppKit coordinates.
    func show(_ frame: CGRect, below other: NSWindow) {
        panel.setFrame(frame, display: true, animate: false)
        panel.orderFrontRegardless()
        other.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}
