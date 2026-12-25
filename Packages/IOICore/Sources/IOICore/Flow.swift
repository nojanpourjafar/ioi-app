import IOIWire

public enum Step: Sendable { case approached, gotContact, contact, selfie }

/// The first unanswered follow-up question, or nil when there is none or the entry is locked.
/// The selfie is optional: skipping it leaves nothing to finish.
public func nextStep(_ entry: Entry, hasContact: Bool, now: Int) -> Step? {
    if entry.deleted || now - entry.occurredAt > editWindow { return nil }
    if entry.approached == .unanswered { return .approached }
    if entry.approached == .yes {
        if entry.gotContact == .unanswered { return .gotContact }
        if entry.gotContact == .yes && !hasContact { return .contact }
    }
    return nil
}

public enum LogCheck: Sendable { case ok, tooSoon, dayFull }

/// Most entries in one day.
public let dailyLimit = 10

/// Whether an entry that happened at `at` is allowed, whenever it arrives.
/// Deleted entries don't count. Pass the `id` of a received entry so that a
/// resend of a known one is not refused.
public func canLog(at: Int, utcOffset: Int, existing: [Entry], id: IOIID? = nil) -> LogCheck {
    if existing.contains(where: { $0.id == id }) { return .ok }
    let live = existing.filter { !$0.deleted }
    if live.contains(where: { abs(at - $0.occurredAt) < 30 }) { return .tooSoon }
    let day = dayNumber(at: at, utcOffset: utcOffset)
    let sameDay = live.filter { dayNumber(at: $0.occurredAt, utcOffset: $0.utcOffset) == day }
    return sameDay.count >= dailyLimit ? .dayFull : .ok
}

/// Applies one entry received from the watch. A known id is left as it is,
/// except that a deletion always wins.
public func merge(_ local: [Entry], _ incoming: Entry) -> [Entry] {
    var result = local
    if let index = result.firstIndex(where: { $0.id == incoming.id }) {
        if incoming.deleted { result[index].deleted = true }
    } else {
        result.append(incoming)
    }
    return result
}
