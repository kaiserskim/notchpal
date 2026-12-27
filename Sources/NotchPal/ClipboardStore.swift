import AppKit
import NotchPalCore
import Observation

/// Remembers what was copied while this is turned on, in memory only.
@MainActor
@Observable
final class ClipboardStore {
    private(set) var history = ClipboardHistory()
    /// The entry that was last put back on the clipboard.
    private(set) var current: UUID?
    /// macOS can be told to keep apps from looking at the clipboard.
    private(set) var isBlocked = false

    @ObservationIgnored private let settings: Preferences
    @ObservationIgnored private let status: StatusCenter
    @ObservationIgnored private let pasteboard = NSPasteboard.general
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastChange = 0
    @ObservationIgnored private var nextExpiry: Date?
    @ObservationIgnored private var thumbnails: [UUID: NSImage] = [:]
    @ObservationIgnored private var front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    @ObservationIgnored private var previous: (app: String?, until: Date)?

    init(settings: Preferences, status: StatusCenter) {
        self.settings = settings
        self.status = status
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, self.settings.clearClipboardOnLock { self.clear() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            let app = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self else { return }
                self.previous = (self.front, Date())
                self.front = app
            }
        }
        track()
    }

    private func track() {
        let (isOn, limit, hours) = withObservationTracking {
            (settings.showClipboard, settings.clipboardLimit, settings.clipboardHours)
        } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        history.limit = limit
        history.lifetime = hours == 0 ? nil : Double(hours) * 3600
        nextExpiry = history.expire(now: Date())
        if !isOn { stop() } else if timer == nil { start() }
    }

    private func start() {
        // What was copied before this was turned on stays out of it.
        lastChange = pasteboard.changeCount
        // There is no notification for this. Comparing a number is all it takes.
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        clear()
    }

    private func check() {
        if let nextExpiry, nextExpiry <= Date() { self.nextExpiry = history.expire(now: Date()) }
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        current = nil
        #if compiler(>=6.2)
        if #available(macOS 15.4, *) {
            isBlocked = pasteboard.accessBehavior == .alwaysDeny
            if isBlocked { return }
        }
        #endif
        let types = Set((pasteboard.pasteboardItems ?? []).flatMap(\.types) + (pasteboard.types ?? [])).map(\.rawValue)
        // Someone who copies a password often switches apps right away.
        let left = previous.flatMap { $0.until.timeIntervalSinceNow > -2 ? $0.app : nil }
        // The kind of content comes first: private content is never even read.
        let ignored = ClipboardPrivacy.defaultIgnoredApps + settings.ignoredApps
        guard ClipboardPrivacy.allows(types: types, sources: [front, left], ignoredApps: ignored) else { return }
        let named = types.contains(ClipboardPrivacy.sourceType)
            ? pasteboard.string(forType: NSPasteboard.PasteboardType(ClipboardPrivacy.sourceType)) : nil
        guard ClipboardPrivacy.allows(types: [], sources: [named], ignoredApps: ignored), let content = read(),
              // Something else, that has not been checked, may have been copied meanwhile.
              pasteboard.changeCount == lastChange else { return }
        history.add(ClipboardEntry(content: content, source: named ?? front, date: Date()))
        nextExpiry = history.expire(now: Date())
        thumbnails = thumbnails.filter { id, _ in history.entries.contains { $0.id == id } }
    }

    private func read() -> ClipboardEntry.Content? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty { return .files(urls) }
        if let text = pasteboard.string(forType: .string), !text.isEmpty { return .text(text) }
        guard settings.clipboardImages, let type = pasteboard.availableType(from: [.png, .tiff]),
              let data = pasteboard.data(forType: type) else { return nil }
        return .image(data, type: type.rawValue)
    }

    // MARK: Actions

    func copy(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        switch entry.content {
        case .text(let text): pasteboard.setString(text, forType: .string)
        case .image(let data, let type): pasteboard.setData(data, forType: NSPasteboard.PasteboardType(type))
        case .files(let urls): pasteboard.writeObjects(urls as [NSURL])
        }
        // It is in the list already.
        lastChange = pasteboard.changeCount
        current = entry.id
    }

    func remove(_ entry: ClipboardEntry) {
        history.remove(entry.id)
        thumbnails[entry.id] = nil
    }

    func clear() {
        history.removeAll()
        thumbnails = [:]
        current = nil
    }

    func thumbnail(of entry: ClipboardEntry) async -> NSImage? {
        if let image = thumbnails[entry.id] { return image }
        guard case .image(let data, _) = entry.content else { return nil }
        let image = await Task.detached(priority: .userInitiated) { Artwork.decode(data, size: 160) }.value
        guard let image, history.entries.contains(where: { $0.id == entry.id }) else { return nil }
        let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        thumbnails[entry.id] = thumbnail
        return thumbnail
    }
}
