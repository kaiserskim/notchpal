import Foundation

public struct Note: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var modified: Date

    public init(id: UUID = UUID(), text: String = "", modified: Date) {
        self.id = id
        self.text = text
        self.modified = modified
    }

    public var isEmpty: Bool { !text.contains { !$0.isWhitespace } }

    /// The first line that says something.
    public var title: String {
        let start = String(String.UnicodeScalarView(text.unicodeScalars.prefix(1_000)))
        let line = start.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return line.map { String(String.UnicodeScalarView($0.unicodeScalars.prefix(100))) } ?? "New Note"
    }
}

/// Keeps small lists in a file only this user can read.
public struct PrivateFile<Value: Codable & Sendable>: Sendable {
    public let url: URL
    public init(_ url: URL) { self.url = url }

    /// Nil if there is nothing yet. A file that cannot be read is put aside
    /// rather than overwritten by the next save.
    public func load() -> Value? {
        if let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Value.self, from: data) { return value }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let name = url.deletingPathExtension().lastPathComponent + " (damaged)"
        let aside = FileNaming.available(name: name, fileExtension: url.pathExtension, in: url.deletingLastPathComponent())
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    public func save(_ value: Value) throws {
        let data = try JSONEncoder().encode(value)
        // Written to a new file first, so that a crash cannot leave half of it.
        let new = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(new.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: new)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
