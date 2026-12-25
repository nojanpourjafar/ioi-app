import Foundation

/// All that the Home Screen widget and the control are told: today's marks. No ids, contacts or selfies.
/// The app is the only writer of its file in the shared container; the widget extension only reads it.
/// No file means signed out, erased or never set up.
struct WidgetDay: Codable, Equatable {
    /// When the day rolls over, in seconds since 1970.
    let until: Int
    let marks: [DayMark]
    /// No more can be logged today.
    let full: Bool

    /// What still holds at `time`: after the roll-over the line is empty.
    func at(_ time: Int) -> WidgetDay {
        time < until ? self : WidgetDay(until: until, marks: [], full: false)
    }

    static var file: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "today.json")
    }

    static func read(from file: URL? = WidgetDay.file) -> WidgetDay? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetDay.self, from: data)
    }

    /// nil removes the file. True when what is saved changed.
    static func save(_ day: WidgetDay?, to file: URL? = WidgetDay.file) -> Bool {
        guard let file else { return false }
        guard let day else { return (try? FileManager.default.removeItem(at: file)) != nil }
        guard day != read(from: file), let data = try? JSONEncoder().encode(day) else { return false }
        // Written while the phone may be locked (entries can arrive from the watch).
        return (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}
