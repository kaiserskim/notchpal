import AppKit
import NotchPalCore
import Observation
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Equatable, Sendable {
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
    /// Whether the clipboard held a file or image when the notch was opened.
    private(set) var canPaste = false

    let settings: Preferences
    @ObservationIgnored private let status: StatusCenter
    let converter = Converter()
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isRefreshing = false

    private nonisolated static let storage = AppFolder.url.appendingPathComponent("Shelf")
    private nonisolated static let index = AppFolder.url.appendingPathComponent("shelf.json")

    init(settings: Preferences, status: StatusCenter) {
        self.settings = settings
        self.status = status
        try? FileManager.default.createDirectory(at: Self.storage, withIntermediateDirectories: true)
        Task { await load() }
    }

    /// What buttons act on: the selection, or everything when nothing is selected.
    var targets: [ShelfItem] { selection.isEmpty ? items : items.filter { selection.contains($0.id) } }

    // MARK: Adding

    func add(_ urls: [URL]) {
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
        var known = Set(items.map(\.url.path))
        for url in urls {
            var url = url.standardizedFileURL
            // Files in temporary folders are about to disappear. Keep a copy.
            if url.resolvingSymlinksInPath().path.hasPrefix(temporary),
               let copy = try? FileNaming.place(url, in: Self.storage, move: false) {
                url = copy
            }
            guard known.insert(url.path).inserted else { continue }
            items.append(ShelfItem(id: UUID(), url: url, bookmark: try? url.bookmarkData()))
        }
        // The buttons are about to be used for what is new, not for something
        // selected earlier.
        selection = []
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
        let png = pasteboard.data(forType: .png)
        guard let data = png ?? pasteboard.data(forType: .tiff) else { return false }
        Task {
            // Turning a large screenshot into a PNG takes a moment.
            let result = await Self.onFileQueue { () -> Result<URL, Error> in
                Result {
                    guard let png = png ?? NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
                        throw ToolError("The image could not be read.")
                    }
                    let url = FileNaming.available(name: "Pasted image", fileExtension: "png", in: Self.storage)
                    try png.write(to: url, options: .withoutOverwriting)
                    return url
                }
            }
            switch result {
            case .success(let url): add([url])
            case .failure(let error): show(error.localizedDescription, isError: true)
            }
        }
        return true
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

    /// Nil puts results next to the original.
    private var resultDirectory: URL? {
        settings.saveToDownloads ? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first : nil
    }

    func convertTargets(to format: FileFormat) {
        let chosen = targets, directory = resultDirectory
        guard !chosen.isEmpty else { return }
        Task {
            var results: [URL] = []
            var failure: String?
            var note: String?
            await status.perform("Converting…", on: .files) {
                for item in chosen {
                    do {
                        let output = try await converter.convert(item.url, to: format, directory: directory, fallbackDirectory: Self.storage)
                        results.append(output.url)
                        note = note ?? output.note
                    } catch {
                        failure = failure ?? "\(item.url.lastPathComponent): \(error.localizedDescription)"
                    }
                }
            }
            addAndSelect(results)
            if let failure {
                show(failure, isError: true)
            } else {
                show(note ?? "Converted \(Self.count(results)) to \(format.rawValue.uppercased())")
            }
        }
    }

    private func addAndSelect(_ results: [URL]) {
        add(results)
        selection = Set(items.filter { item in results.contains { $0.path == item.url.path } }.map(\.id))
    }

    // MARK: Merging and reading text

    var canMerge: Bool {
        let targets = targets
        return settings.mergePDFs && targets.count > 1 && targets.allSatisfy { FileKind(fileExtension: $0.url.pathExtension) == .pdf }
    }

    func mergeTargets() {
        guard canMerge else { return }
        var urls = targets.map(\.url)
        // The way Finder sorts names, so that "10" comes after "9".
        if settings.mergeByName { urls.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } }
        let (inputs, directory) = (urls, resultDirectory)
        Task {
            do {
                let output = try await status.perform("Merging…", on: .files) {
                    await Result { try await converter.merge(inputs, directory: directory, fallbackDirectory: Self.storage) }
                }.get()
                addAndSelect([output])
                show("Merged \(inputs.count) PDFs into \(output.lastPathComponent)")
            } catch { show(error.localizedDescription, isError: true) }
        }
    }

    var canCopyText: Bool {
        let targets = targets
        return settings.copyTextFromImages && !targets.isEmpty && targets.allSatisfy { FileKind(fileExtension: $0.url.pathExtension) == .image }
    }

    func copyTextOfTargets() {
        guard canCopyText else { return }
        let chosen = targets, keepsLines = settings.keepLineBreaks
        Task {
            var texts: [String] = []
            var failure: String?
            await status.perform("Reading text…", on: .files) {
                for item in chosen {
                    do { texts.append(try await converter.readText(in: item.url, keepsLines: keepsLines)) } catch {
                        failure = failure ?? "\(item.url.lastPathComponent): \(error.localizedDescription)"
                    }
                }
            }
            if !texts.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(texts.joined(separator: "\n\n"), forType: .string)
                canPaste = false
            }
            if let failure { show(failure, isError: true) } else { show("Copied the text of \(Self.count(chosen.map(\.url)))") }
        }
    }

    // MARK: State

    private func show(_ text: String, isError: Bool = false) { status.show(text, on: .files, isError: isError) }

    private static func count(_ urls: [URL]) -> String {
        urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
    }

    /// Looks at files away from the main thread, because one on a network drive
    /// that went away can take a long time to answer.
    private static let fileQueue = DispatchQueue(label: "app.notchpal.shelf", qos: .userInitiated)

    private static func onFileQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in fileQueue.async { continuation.resume(returning: work()) } }
    }

    /// Follows files that moved and drops the ones that are gone.
    func refresh() {
        canPaste = DropContainerView.canAccept(.general)
        guard isLoaded, !isRefreshing else { return }
        isRefreshing = true
        let before = items
        Task {
            let (apps, after) = await Self.onFileQueue { (Converter.findApps(), before.map(Self.locate)) }
            isRefreshing = false
            if converter.appURLs != apps { converter.appURLs = apps }
            for (old, new) in zip(before, after) where old != new {
                // It may have been moved or removed here in the meantime.
                guard let index = items.firstIndex(of: old) else { continue }
                if let new { items[index] = new } else { items.remove(at: index) }
            }
            selection.formIntersection(items.map(\.id))
            if before.map(Optional.some) != after { save() }
        }
    }

    /// Nil if the file is gone.
    private nonisolated static func locate(_ item: ShelfItem) -> ShelfItem? {
        if FileManager.default.fileExists(atPath: item.url.path) { return item }
        guard let bookmark = item.bookmark, let found = resolve(bookmark),
              !found.url.pathComponents.contains(".Trash") else { return nil }
        return ShelfItem(id: item.id, url: found.url, bookmark: found.bookmark)
    }

    private nonisolated static func resolve(_ bookmark: Data) -> (url: URL, bookmark: Data)? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &isStale),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (url, isStale ? (try? url.bookmarkData()) ?? bookmark : bookmark)
    }

    private func save() {
        // Saving earlier would lose what has not been loaded yet.
        guard isLoaded else { return }
        let bookmarks = items.compactMap(\.bookmark)
        try? JSONEncoder().encode(bookmarks).write(to: Self.index, options: .atomic)
    }

    private func load() async {
        let index = Self.index
        let (apps, loaded) = await Self.onFileQueue { () -> ([OfficeApp: URL], [ShelfItem]) in
            let data = (try? Data(contentsOf: index)) ?? Data()
            let bookmarks = (try? JSONDecoder().decode([Data].self, from: data)) ?? []
            return (Converter.findApps(), bookmarks.compactMap { bookmark in
                Self.resolve(bookmark).map { ShelfItem(id: UUID(), url: $0.url, bookmark: $0.bookmark) }
            })
        }
        converter.appURLs = apps
        let added = Set(items.map(\.url.path))
        items.insert(contentsOf: loaded.filter { !added.contains($0.url.path) }, at: 0)
        isLoaded = true
        if !added.isEmpty { save() }
    }
}

private extension Result where Failure == Error {
    init(_ body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
