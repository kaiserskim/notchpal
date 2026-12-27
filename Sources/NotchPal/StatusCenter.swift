import Foundation
import Observation

/// Short-lived result of the last action, shown below the tab it belongs to.
@MainActor
@Observable
final class StatusCenter {
    struct Message {
        let tab: NotchTab
        let text: String
        let isError: Bool
        let undo: (() -> Void)?
    }

    private(set) var message: Message?
    /// What is being worked on, one entry per action.
    private(set) var work: [(id: UUID, tab: NotchTab, text: String)] = []
    @ObservationIgnored private var expiry: Task<Void, Never>?

    func isShown(on tab: NotchTab) -> Bool { message?.tab == tab || work.contains { $0.tab == tab } }

    func show(_ text: String, on tab: NotchTab, isError: Bool = false, undo: (() -> Void)? = nil) {
        message = Message(tab: tab, text: text, isError: isError, undo: undo)
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isError || undo != nil ? 10 : 5))
            if !Task.isCancelled { self?.message = nil }
        }
    }

    func clear() {
        expiry?.cancel()
        message = nil
    }

    func perform<T>(_ text: String, on tab: NotchTab, _ action: () async -> T) async -> T {
        let id = UUID()
        work.append((id, tab, text))
        defer { work.removeAll { $0.id == id } }
        return await action()
    }
}

/// The app's own folder. Only this user can look into it.
enum AppFolder {
    static let url = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NotchPal")

    static func prepare() {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }
}
