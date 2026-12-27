import AppKit
import NotchPalCore
import Observation
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    /// Follows the file if it is moved or renamed.
    var bookmark: Data?
}

/// Files parked in the notch. The shelf points at files where they are; only
/// content that has no file yet (a pasted image, a file dragged from a web page)
/// is stored in the app's own folder.
@MainActor
@Observable
final class ShelfStore {
    private(set) var items: [ShelfItem] = []
    var selection: Set<UUID> = []
    private(set) var runningConversions = 0
    private(set) var message: Message?
    /// Whether the clipboard held a file or image when the notch was opened.
    private(set) var canPaste = false

    struct Message: Equatable {
        let text: String
        let isError: Bool
    }

    @ObservationIgnored private var messageTask: Task<Void, Never>?
    @ObservationIgnored let converter = Converter()

    private static let supportDirectory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NotchPal")
    private static let storage = supportDirectory.appendingPathComponent("Shelf")
    private static let index = supportDirectory.appendingPathComponent("shelf.json")

    init() {
        try? FileManager.default.createDirectory(at: Self.storage, withIntermediateDirectories: true)
        load()
    }

    /// What buttons act on: the selection, or everything when nothing is selected.
    var targets: [ShelfItem] { selection.isEmpty ? items : items.filter { selection.contains($0.id) } }

    // MARK: Adding

    func add(_ urls: [URL]) {
        for url in urls {
            var url = url.standardizedFileURL
            // Files in temporary folders are about to disappear. Keep a copy.
            let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
            if url.resolvingSymlinksInPath().path.hasPrefix(temporary),
               let copy = try? FileNaming.place(url, in: Self.storage, move: false) {
                url = copy
            }
            guard !items.contains(where: { $0.url.path == url.path }) else { continue }
            items.append(ShelfItem(id: UUID(), url: url, bookmark: try? url.bookmarkData()))
        }
        save()
    }

    /// Takes files, promised files (Photos, Mail, browsers) or image data.
    func add(from pasteboard: NSPasteboard) -> Bool {
        let filesOnly: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: filesOnly) as? [URL], !urls.isEmpty {
            add(urls)
            return true
        }
        if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
            as? [NSFilePromiseReceiver], !promises.isEmpty {
            let queue = OperationQueue()
            for promise in promises {
                promise.receivePromisedFiles(atDestination: Self.storage, options: [:], operationQueue: queue) {
                    @Sendable [weak self] url, error in
                    let failure = error?.localizedDescription
                    Task { @MainActor in
                        if let failure { self?.show(failure, isError: true) } else { self?.add([url]) }
                    }
                }
            }
            return true
        }
        if let data = Self.pngData(from: pasteboard) {
            let url = FileNaming.available(name: "Pasted image", fileExtension: "png", in: Self.storage)
            do {
                try data.write(to: url)
                add([url])
                return true
            } catch {
                show(error.localizedDescription, isError: true)
            }
        }
        return false
    }

    private static func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        return pasteboard.data(forType: .tiff)
            .flatMap(NSBitmapImageRep.init(data:))?
            .representation(using: .png, properties: [:])
    }

    // MARK: Clipboard

    func paste() {
        if !add(from: .general) { show("There is no file or image on the clipboard.", isError: true) }
    }

    func copy() {
        let urls = targets.map(\.url)
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls as [NSURL])
        canPaste = true
        show("Copied \(Self.count(urls))")
    }

    // MARK: Organizing

    func transferToFolder(move: Bool) {
        let chosen = targets
        guard !chosen.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = move ? "Move" : "Copy"
        panel.message = "\(move ? "Move" : "Copy") \(Self.count(chosen.map(\.url))) to:"
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard response == .OK, let folder = panel.url else { return }
            self?.transfer(chosen, to: folder, move: move)
        }
    }

    private func transfer(_ chosen: [ShelfItem], to folder: URL, move: Bool) {
        Task {
            var failures: [String] = []
            for item in chosen {
                let source = item.url
                do {
                    let placed = try await Task.detached { try FileNaming.place(source, in: folder, move: move) }.value
                    if move { replaceURL(of: item.id, with: placed) }
                } catch {
                    failures.append(error.localizedDescription)
                }
            }
            let done = chosen.count - failures.count
            if let failure = failures.first {
                show(failure, isError: true)
            } else {
                show("\(move ? "Moved" : "Copied") \(done == 1 ? "1 file" : "\(done) files") to \(folder.lastPathComponent)")
            }
        }
    }

    private func replaceURL(of id: UUID, with url: URL) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].url = url
        items[index].bookmark = try? url.bookmarkData()
        save()
    }

    func reveal() { NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url)) }
    func open(_ item: ShelfItem) { NSWorkspace.shared.open(item.url) }

    func airDrop() {
        let urls = targets.map(\.url)
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            show("AirDrop is not available.", isError: true)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    /// Takes files off the shelf. The files themselves stay where they are,
    /// except the shelf's own copies, which go to the Trash.
    func remove(_ removed: [ShelfItem]) {
        for item in removed where item.url.path.hasPrefix(Self.storage.path + "/") {
            try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        }
        let ids = Set(removed.map(\.id))
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        save()
    }

    // MARK: Converting

    var conversionFormats: [FileFormat] {
        ConversionCatalog.commonTargets(fileExtensions: targets.map(\.url.pathExtension), apps: converter.installedApps)
    }

    func convertTargets(to format: FileFormat) {
        let chosen = targets
        guard !chosen.isEmpty else { return }
        runningConversions += 1
        Task {
            var results: [URL] = []
            var failure: String?
            var note: String?
            for item in chosen {
                do {
                    let output = try await converter.convert(item.url, to: format, fallbackDirectory: Self.storage)
                    results.append(output.url)
                    note = note ?? output.note
                } catch {
                    failure = failure ?? "\(item.url.lastPathComponent): \(error.localizedDescription)"
                }
            }
            runningConversions -= 1
            add(results)
            selection = Set(items.filter { item in results.contains { $0.path == item.url.path } }.map(\.id))
            if let failure {
                show(failure, isError: true)
            } else {
                show(note ?? "Converted \(Self.count(results)) to \(format.rawValue.uppercased())")
            }
        }
    }

    // MARK: State

    private func show(_ text: String, isError: Bool = false) {
        message = Message(text: text, isError: isError)
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isError ? 10 : 5))
            if !Task.isCancelled { self?.message = nil }
        }
    }

    private static func count(_ urls: [URL]) -> String {
        urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
    }

    /// Follows files that moved and drops the ones that are gone.
    func refresh() {
        converter.refreshInstalledApps()
        canPaste = DropContainerView.canAccept(.general)
        var changed = false
        items = items.compactMap { item in
            if FileManager.default.fileExists(atPath: item.url.path) { return item }
            changed = true
            guard let bookmark = item.bookmark else { return nil }
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &isStale),
                  FileManager.default.fileExists(atPath: url.path),
                  !url.pathComponents.contains(".Trash") else { return nil }
            var item = item
            item.url = url
            if isStale { item.bookmark = try? url.bookmarkData() }
            return item
        }
        selection.formIntersection(items.map(\.id))
        if changed { save() }
    }

    private func save() {
        let bookmarks = items.compactMap(\.bookmark)
        try? JSONEncoder().encode(bookmarks).write(to: Self.index, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.index),
              let bookmarks = try? JSONDecoder().decode([Data].self, from: data) else { return }
        for bookmark in bookmarks {
            var isStale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &isStale),
               FileManager.default.fileExists(atPath: url.path) {
                items.append(ShelfItem(id: UUID(), url: url, bookmark: bookmark))
            }
        }
    }
}
