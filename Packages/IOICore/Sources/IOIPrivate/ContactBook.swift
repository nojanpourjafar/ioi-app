import IOIWire

/// Deliberately not Codable, so it cannot be put into a payload by accident.
public struct Contact: Equatable, Sendable {
    public enum Kind: String, Sendable { case instagram, number }
    public var kind: Kind
    public var value: String
    public init(kind: Kind, value: String) {
        self.kind = kind
        self.value = value
    }
}

/// One account's contacts by entry id. A plain value with no shared state;
/// the caller keeps one file per account.
///
/// File format: a header line, then `id TAB kind TAB value` per line,
/// with backslash, TAB, LF and CR backslash-escaped.
public struct ContactBook: Sendable {
    private static let header = "contacts 1"
    private var contacts: [IOIID: Contact] = [:]

    public init() {}

    /// Returns nil for damaged or unknown input, so the caller can keep the
    /// file instead of overwriting it with a partial book.
    public init?(fileContents: String) {
        // Scalars, not Characters: a combining mark must not fuse with a separator.
        var lines = fileContents.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count >= 2, lines.removeLast().isEmpty,
              String(lines.removeFirst()) == Self.header else { return nil }
        for line in lines {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3,
                  let id = Self.unescape(fields[0]),
                  let kind = Contact.Kind(rawValue: String(fields[1])),
                  let value = Self.unescape(fields[2]),
                  contacts.updateValue(Contact(kind: kind, value: value), forKey: IOIID(raw: id)) == nil
            else { return nil }
        }
    }

    public var fileContents: String {
        let lines = contacts.sorted { $0.key.raw < $1.key.raw }.map { id, contact in
            "\(Self.escape(id.raw))\t\(contact.kind.rawValue)\t\(Self.escape(contact.value))\n"
        }
        return Self.header + "\n" + lines.joined()
    }

    public func get(_ id: IOIID) -> Contact? {
        contacts[id]
    }

    public mutating func set(_ contact: Contact?, for id: IOIID) {
        contacts[id] = contact
    }

    private static func escape(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out.append("\\"); out.append("\\")
            case "\t": out.append("\\"); out.append("t")
            case "\n": out.append("\\"); out.append("n")
            case "\r": out.append("\\"); out.append("r")
            default: out.append(scalar)
            }
        }
        return String(out)
    }

    private static func unescape(_ text: Substring.UnicodeScalarView) -> String? {
        var out = String.UnicodeScalarView()
        var escaped = false
        for scalar in text {
            if escaped {
                switch scalar {
                case "\\": out.append("\\")
                case "t": out.append("\t")
                case "n": out.append("\n")
                case "r": out.append("\r")
                default: return nil
                }
                escaped = false
            } else if scalar == "\\" {
                escaped = true
            } else {
                out.append(scalar)
            }
        }
        return escaped ? nil : String(out)
    }
}
