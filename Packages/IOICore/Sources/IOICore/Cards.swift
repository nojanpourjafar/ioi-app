import IOIWire

/// The weekly card two friends share. A pair's card follows from the week and the two ids, so
/// changing this list, even adding to it, gives old and new versions of the app different cards.
public let weekCards = [
    "Thank someone by name.",
    "Message a friend you haven't talked to in a month.",
    "Tell a friend about something they did that you liked.",
    "Ask someone at home how their week is going, and let them finish.",
    "Ask someone older in your family what they liked doing at your age.",
    "Say hello first to someone you know.",
    "Ask how something went that a friend had coming up.",
    "Help with one small thing at home before anyone asks.",
    "Tell a friend about a song, show or book you think they'd like.",
    "Ask someone you know for a recommendation, and give it a go.",
    "Let a friend or someone at home pick what you watch or play.",
    "Put your phone away while someone you know is telling you something.",
    "Tell someone you know what you think they're good at doing.",
    "Ask one question you've been sitting on, in class, at work or at a club.",
    "Invite a friend to join something you're already doing. No is a fine answer.",
    "Remind a friend of a good memory you share.",
    "Thank someone who helps you most weeks, like a teacher or a coach.",
    "Ask a friend or someone at home to show you something they're good at.",
    "Reply to a friend you've been meaning to get back to.",
    "Tell a friend about something that made you think of them.",
]

/// The index in `weekCards` for two people in the week starting on `week`, a Monday's day number.
/// It moves on by one each week, so a pair sees every card before any repeats.
public func weekCard(_ a: UserID, _ b: UserID, week: Int) -> Int {
    // FNV-1a: unlike `Hasher`, the same on every phone and every launch.
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in (min(a.raw, b.raw) + max(a.raw, b.raw)).utf8 {
        hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
    }
    let count = weekCards.count
    return (Int(hash % UInt64(count)) + (week + 3) / 7 % count) % count
}
