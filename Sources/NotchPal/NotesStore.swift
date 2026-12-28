import Foundation
import NotchPalCore
import Observation

@MainActor
@Observable
final class NotesStore {
    private(set) var notes: [Note] = []
    private(set) var selectedID: UUID?
    /// Goes up when the editor should take the keyboard.
    private(set) var focusRequests = 0

    @ObservationIgnored private let status: StatusCenter
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    private nonisolated static let file = PrivateFile<[Note]>(AppFolder.url.appendingPathComponent("notes.json"))
    static let maximumLength = 100_000

    init(status: StatusCenter) {
        self.status = status
        Task {
            let loaded = await Task.detached { Self.file.load() ?? [] }.value
            var known = Set(notes.map(\.id))
            notes += loaded.filter { known.insert($0.id).inserted }
            isLoaded = true
            selectedID = selectedID ?? notes.first?.id
        }
    }

    var selected: Note? { notes.first { $0.id == selectedID } }

    func select(_ id: UUID) {
        dropEmpty(except: id)
        selectedID = id
    }

    func add() {
        dropEmpty(except: nil)
        let note = Note(modified: Date())
        notes.insert(note, at: 0)
        selectedID = note.id
        focusRequests += 1
    }

    func update(_ id: UUID, text: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].modified = Date()
        scheduleSave()
    }

    func remove(_ note: Note) {
        guard let index = notes.firstIndex(of: note) else { return }
        notes.remove(at: index)
        if selectedID == note.id { selectedID = notes.indices.contains(index) ? notes[index].id : notes.last?.id }
        scheduleSave()
        guard !note.isEmpty else { return }
        status.show("Deleted “\(note.title)”", on: .notes) { [weak self] in
            guard let self else { return }
            notes.insert(note, at: min(index, notes.count))
            selectedID = note.id
            scheduleSave()
        }
    }

    /// Called when the notch opens and closes: newest first, without empty ones.
    func tidy() {
        guard isLoaded else { return }
        dropEmpty(except: nil)
        notes.sort { $0.modified > $1.modified }
        if selected == nil { selectedID = notes.first?.id }
    }

    private func dropEmpty(except kept: UUID?) {
        notes.removeAll { $0.isEmpty && $0.id != kept }
    }

    // MARK: Saving

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// Also called right before quitting.
    func save() {
        guard isLoaded, saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        do { try Self.file.save(notes.filter { !$0.isEmpty }) } catch {
            status.show("Your notes could not be saved: \(error.localizedDescription)", on: .notes, isError: true)
        }
    }
}
