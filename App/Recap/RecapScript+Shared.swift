import Foundation
import IOIWire

extension RecapScript {
    /// - Parameters:
    ///   - entries: one day's entries, as they would be uploaded (`Entry.shared`).
    ///   - day: that day's number (`dayNumber(at:utcOffset:)`).
    ///   - name: the person's display name.
    init?(entries: [SharedIOI], day: Int, name: String) {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE d MMM"
        self.init(entries: entries.map { RecapEntry($0) },
                  date: format.string(from: Date(timeIntervalSince1970: Double(day) * 86400)),
                  name: name)
    }
}

extension RecapEntry {
    init(_ shared: SharedIOI) {
        // Same threshold as IOICore.isLate, which takes a local Entry.
        self.init(id: shared.id.raw, occurredAt: shared.occurredAt, utcOffset: shared.utcOffset,
                  approached: shared.approached, late: shared.loggedAt - shared.occurredAt > 600)
    }
}
