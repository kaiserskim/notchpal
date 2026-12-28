import AppKit
import AudioToolbox
import CoreAudio
import NotchPalCore
import Observation

/// Shows volume and brightness in the notch when they change. With the
/// Accessibility permission it also handles the keys itself, so that macOS does
/// not show the same thing a second time.
@MainActor
@Observable
final class LevelMonitor {
    private(set) var level: Level?

    /// Whether there is a notch to show anything in.
    @ObservationIgnored var hasNotch: () -> Bool = { false }

    @ObservationIgnored private let settings: Preferences
    @ObservationIgnored private var volume: VolumeControl?
    @ObservationIgnored private let brightness = BrightnessControl()
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    init(settings: Preferences) {
        self.settings = settings
        // Sent when an app is given or loses the Accessibility permission.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                // The permission takes effect a moment later.
                try? await Task.sleep(for: .seconds(1))
                self?.updateTap()
            }
        }
        track()
    }

    private func track() {
        let isOn = withObservationTracking { settings.showLevels } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        if isOn, volume == nil {
            volume = VolumeControl { [weak self] in
                guard let self, self.settings.showVolume, let level = self.volume?.level else { return }
                self.show(level)
            }
        } else if !isOn {
            volume?.stop()
            volume = nil
            hideTask?.cancel()
            level = nil
        }
        updateTap()
    }

    private func show(_ level: Level) {
        self.level = level
        hideTask?.cancel()
        hideTask = Task { [weak self, seconds = settings.levelSeconds] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.level = nil }
        }
    }

    // MARK: Keys

    /// Listens for the special keys on the top row. The mask leaves out all
    /// other keys, so what is being typed never gets here.
    func updateTap() {
        guard settings.showLevels, WindowMover.isTrusted else {
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
            return
        }
        guard tap == nil else { return }
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<LevelMonitor>.fromOpaque(context).takeUnretainedValue()
            // The tap runs on the main run loop.
            let isHandled = MainActor.assumeIsolated { monitor.handle(type, event) }
            return isHandled ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    /// Returns whether macOS should not see the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, WindowMover.isTrusted { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let event = NSEvent(cgEvent: event), event.type == .systemDefined, event.subtype.rawValue == 8,
              let key = MediaKeyEvent(data1: event.data1), hasNotch(), !Self.isScreenLocked else { return false }
        let flags = event.modifierFlags.intersection([.shift, .option, .control, .command])
        // Other combinations do something else, like opening System Settings.
        guard flags.isEmpty || flags == [.shift, .option] else { return false }
        let isFine = !flags.isEmpty
        let replaces = settings.replaceSystemLevels
        return key.isVolume ? handleVolume(key, isFine, replaces) : handleBrightness(key, isFine, replaces)
    }

    private func handleVolume(_ key: MediaKeyEvent, _ isFine: Bool, _ replaces: Bool) -> Bool {
        // Without replacing it, VolumeControl notices the change.
        guard replaces, settings.showVolume, let volume, let level = volume.level else { return false }
        if key.key == .mute {
            if key.isDown, !key.isRepeat { guard volume.setMuted(!level.isMuted) else { return false } }
        } else if key.isDown {
            let up = key.key == .volumeUp
            if level.isMuted, up { _ = volume.setMuted(false) }
            guard volume.set(Level.step(level.value, up: up, fine: isFine)) else { return false }
            volume.playFeedback()
        }
        if key.isDown, let level = volume.level { show(level) }
        return true
    }

    private func handleBrightness(_ key: MediaKeyEvent, _ isFine: Bool, _ replaces: Bool) -> Bool {
        guard settings.showBrightness, let value = brightness.value else { return false }
        guard replaces else {
            // macOS fades to the new value, so look twice.
            if key.isDown {
                Task {
                    for delay in [80, 250] {
                        try? await Task.sleep(for: .milliseconds(delay))
                        if let value = brightness.value { show(Level(kind: .brightness, value: value)) }
                    }
                }
            }
            return false
        }
        guard key.isDown else { return true }
        let new = Level.step(value, up: key.key == .brightnessUp, fine: isFine)
        guard brightness.set(new) else { return false }
        show(Level(kind: .brightness, value: new))
        return true
    }

    /// The notch is not visible on the lock screen.
    private static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    }
}

/// Volume of the current sound output.
@MainActor
final class VolumeControl {
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var last: Level?
    private let onChange: () -> Void
    private var removals: [() -> Void] = []
    private var deviceRemovals: [() -> Void] = []

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let defaultOutput = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
    private static let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
    private static let mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        removals.append(Self.listen(Self.system, Self.defaultOutput) { [weak self] in self?.useDefaultDevice() })
        useDefaultDevice()
    }

    func stop() {
        (removals + deviceRemovals).forEach { $0() }
        removals = []
        deviceRemovals = []
    }

    /// Nil if the output has no volume of its own, like most displays.
    var level: Level? {
        guard let value: Float32 = Self.read(device, Self.volume) else { return nil }
        let isMuted = (Self.read(device, Self.mute) as UInt32?) == 1
        return Level(kind: .volume, value: Double(value), isMuted: isMuted)
    }

    func set(_ value: Double) -> Bool { Self.write(device, Self.volume, Float32(value)) }
    func setMuted(_ isMuted: Bool) -> Bool { Self.write(device, Self.mute, UInt32(isMuted ? 1 : 0)) }

    /// The sound macOS makes for these keys, if it is turned on in its settings.
    func playFeedback() {
        guard UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1 else { return }
        let path = "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff"
        feedback = feedback ?? NSSound(contentsOfFile: path, byReference: true)
        feedback?.stop()
        feedback?.play()
    }
    private var feedback: NSSound?

    private func useDefaultDevice() {
        deviceRemovals.forEach { $0() }
        device = Self.read(Self.system, Self.defaultOutput) ?? AudioObjectID(kAudioObjectUnknown)
        // Another output with another volume is not a change worth showing.
        last = level
        deviceRemovals = [Self.volume, Self.mute].map { address in
            Self.listen(device, address) { [weak self] in self?.changed() }
        }
    }

    private func changed() {
        let level = level
        defer { last = level }
        guard let level, let last, level.isMuted != last.isMuted || abs(level.value - last.value) > 0.001 else { return }
        onChange()
    }

    // MARK: Core Audio

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T: BinaryInteger>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> T? {
        read(object, address, into: T.zero)
    }

    private static func read<T: BinaryFloatingPoint>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> T? {
        read(object, address, into: T.zero)
    }

    private static func read<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, into value: T) -> T? {
        var address = address, value = value, size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(object, &address),
              withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }) == noErr,
              size == UInt32(MemoryLayout<T>.size) else { return nil }
        return value
    }

    private static func write<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var address = address, isSettable = DarwinBoolean(false)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectIsPropertySettable(object, &address, &isSettable) == noErr, isSettable.boolValue else { return false }
        return withUnsafePointer(to: value) {
            AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0) == noErr
        }
    }

    /// Returns what ends it.
    private static func listen(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress,
                               _ action: @escaping @MainActor () -> Void) -> () -> Void {
        var address = address
        let block: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { action() } }
        AudioObjectAddPropertyListenerBlock(object, &address, .main, block)
        return {
            var address = address
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
    }
}

/// Brightness of the built-in display. macOS has no public API for it, so this
/// can stop working with an update; the keys then go to macOS as usual.
@MainActor
final class BrightnessControl {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private let getter = dlsym(library, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: Getter.self) }
    private let setter = dlsym(library, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Setter.self) }
    /// For trying it on a Mac without a display of its own.
    private var simulated: Double? = NotchedScreen.simulatesNotch ? 0.5 : nil

    /// The built-in display, unless the pointer is on another one. The keys then
    /// belong to that.
    private var display: CGDirectDisplayID? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        var display = CGDirectDisplayID(), count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count == 1,
              CGDisplayIsBuiltin(display) != 0 else { return nil }
        return display
    }

    var value: Double? {
        var value: Float = 0
        guard let display, let getter, getter(display, &value) == 0, value.isFinite else { return simulated }
        return Double(value)
    }

    func set(_ value: Double) -> Bool {
        guard let display, let setter else {
            guard simulated != nil else { return false }
            simulated = value
            return true
        }
        return setter(display, Float(value)) == 0
    }
}
