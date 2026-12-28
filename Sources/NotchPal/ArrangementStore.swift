import AppKit
import NotchPalCore
import Observation

@MainActor
@Observable
final class ArrangementStore {
    private(set) var arrangements: [WindowArrangement] = []
    private(set) var isTrusted = WindowMover.isTrusted
    /// The one whose name is being edited.
    var renaming: UUID?

    @ObservationIgnored private let settings: Preferences
    @ObservationIgnored private let status: StatusCenter
    @ObservationIgnored private var isLoaded = false
    private nonisolated static let file = PrivateFile<[WindowArrangement]>(AppFolder.url.appendingPathComponent("arrangements.json"))
    private static let maximumCount = 50

    init(settings: Preferences, status: StatusCenter) {
        self.settings = settings
        self.status = status
        Task {
            let loaded = await Task.detached { (Self.file.load() ?? []).compactMap { $0.checked() } }.value
            var known = Set(arrangements.map(\.id))
            arrangements = loaded.prefix(Self.maximumCount).filter { known.insert($0.id).inserted } + arrangements
            isLoaded = true
        }
    }

    /// Called when the notch opens. There is no notification for this.
    func refresh() {
        if isTrusted != WindowMover.isTrusted { isTrusted = WindowMover.isTrusted }
        renaming = nil
    }

    func saveCurrent() {
        guard arrangements.count < Self.maximumCount else {
            status.show("Remove an arrangement first. There is room for \(Self.maximumCount).", on: .windows, isError: true)
            return
        }
        let current = WindowMover.currentWindows()
        guard !current.isEmpty else {
            status.show("There are no open windows to save.", on: .windows, isError: true)
            return
        }
        let name = WindowArrangement.suggestedName(apps: current.map(\.name))
        arrangements.append(WindowArrangement(name: name, windows: current.map(\.window)))
        save()
        status.show("Saved \(Self.count(current.count))", on: .windows)
    }

    func apply(_ arrangement: WindowArrangement) {
        guard isTrusted else { return WindowMover.requestAccess() }
        guard !status.work.contains(where: { $0.tab == .windows }) else { return }
        let before = WindowArrangement(name: "", windows: WindowMover.currentWindows().map(\.window))
        Task {
            let result = await status.perform("Arranging windows…", on: .windows) {
                await WindowMover.apply(arrangement, launchingApps: settings.launchApps)
            }
            let undo = { [weak self] in
                _ = Task { [weak self] in
                    self?.status.clear()
                    _ = await WindowMover.apply(before, launchingApps: false)
                }
            }
            let apps = result.missing.count == 1 ? "\(result.missing[0]) has no open window." : "\(result.missing.count) apps have no open window."
            if result.moved == 0 {
                status.show(result.missing.isEmpty ? "The windows could not be moved." : apps, on: .windows, isError: true)
            } else {
                status.show("Arranged \(Self.count(result.moved))." + (result.missing.isEmpty ? "" : " " + apps), on: .windows, undo: undo)
            }
        }
    }

    func update(_ arrangement: WindowArrangement) {
        let current = WindowMover.currentWindows()
        guard !current.isEmpty, let index = arrangements.firstIndex(where: { $0.id == arrangement.id }) else { return }
        arrangements[index].windows = Array(current.map(\.window).prefix(WindowArrangement.maximumWindows))
        save()
        status.show("Updated “\(arrangement.name)”", on: .windows)
    }

    func rename(_ id: UUID, to text: String) {
        renaming = nil
        guard let name = WindowArrangement.name(text), let index = arrangements.firstIndex(where: { $0.id == id }) else { return }
        arrangements[index].name = name
        save()
    }

    func remove(_ arrangement: WindowArrangement) {
        guard let index = arrangements.firstIndex(where: { $0.id == arrangement.id }) else { return }
        arrangements.remove(at: index)
        save()
        status.show("Removed “\(arrangement.name)”", on: .windows) { [weak self] in
            guard let self else { return }
            arrangements.insert(arrangement, at: min(index, arrangements.count))
            save()
            status.clear()
        }
    }

    private static func count(_ windows: Int) -> String { windows == 1 ? "1 window" : "\(windows) windows" }

    private func save() {
        guard isLoaded else { return }
        do { try Self.file.save(arrangements) } catch {
            status.show("The arrangement could not be saved: \(error.localizedDescription)", on: .windows, isError: true)
        }
    }
}
