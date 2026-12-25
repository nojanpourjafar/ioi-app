/// Answers and selfie stay editable, and entries can be backdated, this many seconds.
public let editWindow = 48 * 3600

private func floorDiv(_ a: Int, _ b: Int) -> Int {
    a >= 0 ? a / b : (a - b + 1) / b
}

/// Days since 1970-01-01 in the entry's local time, rolling over at 04:00.
public func dayNumber(at: Int, utcOffset: Int) -> Int {
    floorDiv(at + utcOffset - 4 * 3600, 86400)
}

/// Day number of the Monday starting that day's week.
public func weekStart(ofDay day: Int) -> Int {
    // Day 0 was a Thursday, so day -3 was a Monday.
    floorDiv(day + 3, 7) * 7 - 3
}

public func points(iois: Int, approaches: Int) -> Int {
    iois + 3 * approaches
}

public func isLate(_ entry: Entry) -> Bool {
    entry.loggedAt - entry.occurredAt > 600
}

/// Weeks with an approach in the current run. One empty week pauses the run,
/// two in a row end it. The week in progress does not count as empty.
public func braveWeeks(approachDays: [Int], today: Int) -> Int {
    var later = weekStart(ofDay: today)
    var count = 0
    for week in Set(approachDays.map { weekStart(ofDay: $0) }).sorted(by: >) {
        // At most one whole empty week between `week` and `later`.
        if later - week > 14 { break }
        count += 1
        later = min(later, week)
    }
    return count
}
