import AppKit
import ApplicationServices

/// The permission to move windows of other apps and to handle the volume and
/// brightness keys. It has the same name in code as ever, but macOS 27 changed
/// what people see: another title, and from 27.3 on no question any more.
@MainActor
enum AppControl {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// From macOS 27.3 on it can be given for some apps only. `isTrusted` is
    /// true then as well.
    static var isLimited: Bool {
        guard isTrusted, let key = Constant.target, let all = Constant.allApplications else { return false }
        return !AXIsProcessTrustedWithOptions([key: all] as CFDictionary)
    }

    static func mayControl(_ pid: pid_t) -> Bool {
        guard isTrusted else { return false }
        guard isLimited, let key = Constant.target else { return true }
        guard let app = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return AXIsProcessTrustedWithOptions([key: app] as CFDictionary)
    }

    // MARK: What macOS shows

    /// From macOS 27.3 on nothing asks for it. It takes the + button in System Settings.
    static var isAddedByHand: Bool { isVersion(27, 3) }

    static var paneName: String {
        if isAddedByHand { return "System & App Protection Override" }
        return isVersion(27, 0) ? "Device Control and Data Access" : "Accessibility"
    }

    static var hint: String {
        let pane = "System Settings › Privacy & Security › \(paneName)"
        return isAddedByHand ? "In \(pane), click +, choose NotchPal, then Override System Protections." : "Turn on NotchPal in \(pane)."
    }

    /// "27.3" shows what people see there, on any Mac.
    private static let simulated = ProcessInfo.processInfo.environment["NOTCHPAL_SIMULATE_MACOS"]?.split(separator: ".").compactMap { Int($0) }

    private static func isVersion(_ major: Int, _ minor: Int) -> Bool {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let version = simulated.flatMap { $0.count == 2 ? ($0[0], $0[1]) : nil } ?? (system.majorVersion, system.minorVersion)
        return version >= (major, minor)
    }

    // MARK: Asking

    /// Leads to where the permission is given, whatever macOS does by itself.
    static func request() {
        guard requestTask == nil else { return }
        if isTrusted {
            if isLimited { openSettings() }
            return
        }
        requestTask = Task {
            defer { requestTask = nil }
            await removeOldEntry()
            // The literal value of kAXTrustedCheckOptionPrompt. From macOS 27.3
            // on it shows nothing, but offers NotchPal behind the + button.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            // Whoever clicks again did not get anywhere with the question of macOS.
            if !isAddedByHand, !hasAsked {
                hasAsked = true
                try? await Task.sleep(for: .seconds(1))
                if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.accessibility.universalAccessAuthWarn" }) { return }
            }
            if !isTrusted { openSettings() }
        }
    }
    private static var requestTask: Task<Void, Never>?
    private static var hasAsked = false

    /// Still the way to it under all of its names.
    private static func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    /// An entry for an earlier build looks allowed in System Settings but is
    /// not, and keeps macOS from asking. This only takes a permission away, and
    /// only from this app. It must not hold up the rest.
    private static func removeOldEntry() async {
        guard let identifier = Bundle.main.bundleIdentifier else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", identifier]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return }
        let end = ContinuousClock.now + .seconds(2)
        while process.isRunning, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
        if process.isRunning { process.terminate() }
    }

    /// New in macOS 27.3. Looked up while running, because older versions of
    /// macOS and Xcode do not have them.
    private enum Constant {
        static let target = find("kAXTrustedCheckOptionTargetBundleIdentifier")
        static let allApplications = find("kAXTrustedCheckTargetAllApplications")

        private static func find(_ name: String) -> String? {
            let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
            return dlsym(everywhere, name)?.assumingMemoryBound(to: CFString.self).pointee as String?
        }
    }
}
