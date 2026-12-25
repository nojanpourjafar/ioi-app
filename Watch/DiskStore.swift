import Foundation

/// The watch state as one atomically written file.
final class DiskStore {
    private let url: URL
    /// Set when an existing file could not be read or set aside, so that it is never overwritten.
    private var blocked = false

    init(directory: URL) {
        url = directory.appendingPathComponent("watch.json")
    }

    func load() -> WatchState {
        guard FileManager.default.fileExists(atPath: url.path) else { return WatchState() }
        do {
            let data = try Data(contentsOf: url)
            if let state = try? JSONDecoder().decode(WatchState.self, from: data) { return state }
            // Damaged: keep a copy for recovery and start again.
            try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("bad-\(UUID().uuidString)"))
        } catch {
            blocked = true
        }
        return WatchState()
    }

    func save(_ state: WatchState) throws {
        if blocked { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}
