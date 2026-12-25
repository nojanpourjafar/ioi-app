import IOIWire

/// How awkward one approach was expected to be and how it was, 1 to 5.
/// Deliberately not Codable, like `Contact`.
public struct Awkwardness: Equatable, Sendable {
    public var expected: Int
    public var was: Int?
    public init(expected: Int, was: Int? = nil) {
        self.expected = expected
        self.was = was
    }
}

/// One account's answers by entry id, kept and escaped like `ContactBook`.
///
/// File format: a header line, then `id TAB expected TAB was` per line, `was` empty until answered.
public struct AwkwardnessBook: Sendable {
    public static let scale = 1...5
    /// The fewest answered approaches worth averaging: from here one odd day moves an average by under a point.
    public static let enough = 5
    private static let header = "awkwardness 1"
    private var answers: [IOIID: Awkwardness] = [:]

    public init() {}

    /// Returns nil for damaged or unknown input.
    public init?(fileContents: String) {
        var lines = fileContents.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count >= 2, lines.removeLast().isEmpty,
              String(lines.removeFirst()) == Self.header else { return nil }
        for line in lines {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3,
                  let id = ContactBook.unescape(fields[0]),
                  let expected = Int(String(fields[1])), Self.scale.contains(expected)
            else { return nil }
            let was = Int(String(fields[2]))
            guard fields[2].isEmpty || was.map(Self.scale.contains) == true,
                  answers.updateValue(Awkwardness(expected: expected, was: was), forKey: IOIID(raw: id)) == nil
            else { return nil }
        }
    }

    public var fileContents: String {
        let lines = answers.sorted { $0.key.raw < $1.key.raw }.map { id, answer in
            "\(ContactBook.escape(id.raw))\t\(answer.expected)\t\(answer.was.map { String($0) } ?? "")\n"
        }
        return Self.header + "\n" + lines.joined()
    }

    public func get(_ id: IOIID) -> Awkwardness? {
        answers[id]
    }

    public mutating func set(_ answer: Awkwardness?, for id: IOIID) {
        answers[id] = answer
    }

    /// The two means over those of `ids` with both answers, in tenths, halves rounded up.
    /// nil with fewer than `enough`.
    public func averages(of ids: [IOIID]) -> (count: Int, expected: Int, was: Int)? {
        let pairs = ids.compactMap { id in
            answers[id].flatMap { answer in answer.was.map { (expected: answer.expected, was: $0) } }
        }
        let count = pairs.count
        guard count >= Self.enough else { return nil }
        func tenths(_ sum: Int) -> Int { (sum * 20 + count) / (count * 2) }
        return (count, tenths(pairs.reduce(0) { $0 + $1.expected }), tenths(pairs.reduce(0) { $0 + $1.was }))
    }
}
