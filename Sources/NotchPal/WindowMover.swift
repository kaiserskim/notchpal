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

    static func requestAccess() {
        // The literal value of kAXTrustedCheckOptionPrompt.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Height of the screen that defines the global coordinate origin.
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    // MARK: Lookup

    /// The frontmost normal window at a point in AppKit coordinates.
    func window(at location: CGPoint) -> WindowInfo? {
        let point = ScreenSpace.flip(location, primaryHeight: Self.primaryHeight)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        let entries = list as? [[String: Any]] ?? []
        for entry in entries {
            // Layer 0 is where document windows live; menus, the Dock etc. are elsewhere.
            guard (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let info = Self.info(entry), info.frame.contains(point) else { continue }
            return info.pid == ProcessInfo.processInfo.processIdentifier ? nil : info
        }
        return nil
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
            let result = apply(target, to: element, pid: window.pid, visible: visible)
            snappedSizes[window.id] = result?.size
            // macOS may run its own edge tiling on the same drop. Have the last word.
            try? await Task.sleep(for: .milliseconds(350))
            if let result, let now = Self.frame(of: element), !Self.matches(result, now) {
                _ = apply(target, to: element, pid: window.pid, visible: visible)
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
        let app = AXUIElementCreateApplication(window.pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement] else { return nil }
        // There is no public API from a window number to an AX element, so match by frame.
        return elements.first { element in
            Self.frame(of: element).map { Self.matches($0, frame) } ?? false
        }
    }

    /// Returns the frame the window ended up with.
    private func apply(_ target: CGRect, to element: AXUIElement, pid: pid_t, visible: CGRect) -> CGRect? {
        // Apps animate (and mangle) frame changes while this is on.
        let app = AXUIElementCreateApplication(pid)
        let enhancedUI = "AXEnhancedUserInterface" as CFString
        var value: CFTypeRef?
        let wasEnhanced = AXUIElementCopyAttributeValue(app, enhancedUI, &value) == .success && (value as? Bool) == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhancedUI, kCFBooleanFalse) }
        defer { if wasEnhanced { AXUIElementSetAttributeValue(app, enhancedUI, kCFBooleanTrue) } }

        // Size is set twice because it is limited by the screen the window is on
        // before the move, and by the space below it.
        Self.setSize(target.size, of: element)
        Self.setPosition(target.origin, of: element)
        Self.setSize(target.size, of: element)
        guard let actual = Self.frame(of: element) else { return nil }
        let origin = SnapLayout.keepOnScreen(origin: target.origin, actualSize: actual.size, visible: visible)
        if origin != actual.origin { Self.setPosition(origin, of: element) }
        return Self.frame(of: element)
    }

    private static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2
            && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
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

    private static func setPosition(_ point: CGPoint, of element: AXUIElement) {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return }
        AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
    }

    private static func setSize(_ size: CGSize, of element: AXUIElement) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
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
