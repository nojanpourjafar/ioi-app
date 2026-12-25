import IOICore
import IOIWire

/// How a file must be protected.
enum FileKind {
    /// Written while the phone may be locked (entries can arrive from the watch).
    case state
    /// Readable like `state`, but it holds friends' data that can be fetched again, so it stays out of backups.
    case friends
    /// Readable only while the phone is unlocked, and kept out of backups.
    case sealed
    case contacts
}

/// Paths are relative to the app's data folder.
protocol Disk {
    /// nil when there is no such file; throws when it exists but cannot be read now.
    func read(_ path: String) throws -> [UInt8]?
    /// Atomic: the old file survives a failed write.
    func write(_ path: String, _ bytes: [UInt8], _ kind: FileKind) throws
    /// Removes a file or a folder.
    func remove(_ path: String)
    func move(_ from: String, to: String) throws
    func list(_ folder: String) -> [String]
}

protocol Coder {
    func encode<T: Encodable>(_ value: T) throws -> [UInt8]
    func decode<T: Decodable>(_ type: T.Type, from bytes: [UInt8]) -> T?
}

/// The clock and the things that leave the app without going to the server.
protocol Device: Sendable {
    func now() -> Int
    func utcOffset(at: Int) -> Int
    func makeID() -> String
    func sendToWatch(count: Int, lastLoggedAt: Int, day: Int, saved: [String])
    func notifyNewEntry(_ id: IOIID)
    /// Waiting or already shown.
    func removeNotification(_ id: IOIID)
    func removeAllNotifications()
    func requestNotifications() async -> Bool
    /// The quiet note that `day`'s film is ready, set for `at`; nil removes it, waiting or shown.
    func eveningNote(day: Int, at: Int?)
    /// What the Home Screen widget and the control may show; nil clears it.
    func showOnWidget(_ day: WidgetDay?)
}

extension Device {
    /// A stand-in device has no widget.
    func showOnWidget(_ day: WidgetDay?) {}
    func removeAllNotifications() {}
    func eveningNote(day: Int, at: Int?) {}
}
