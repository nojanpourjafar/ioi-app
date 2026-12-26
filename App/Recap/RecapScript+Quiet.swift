// A past day with nothing on it: one still card. No imports, so it can be checked anywhere.

struct RecapQuiet: Sendable {
    /// The seven days before, as places along one line.
    var before: [RecapWeek.Mark]
}

extension RecapScript {
    /// - Parameters:
    ///   - day: the empty day's number.
    ///   - mine: my own entries. Only the seven days before `day` are drawn.
    init(quiet day: Int, date: String, name: String, mine: [RecapDated]) {
        let marks = mine.filter { $0.day >= day - 7 && $0.day < day }.map {
            RecapWeek.Mark(at: (Double($0.day - (day - 7)) + Self.hour(of: $0.entry) / 24) / 7,
                           approached: $0.entry.approached, late: $0.entry.late)
        }
        self.beats = []
        self.date = date
        self.name = name
        pull = 0.2
        settled = 1
        total = 5
        quiet = RecapQuiet(before: marks)
    }

    /// The words ease in and nothing else moves. It stays dark: there is no light to flood in.
    func quietFrame(_ quiet: RecapQuiet, at t: Double, reduceMotion rm: Bool) -> RecapFrame {
        let p = rm ? 1 : Self.out(Self.ramp(t, 0.8))
        var items: [RecapItem] = [
            .text(RecapText(string: date, x: 24, top: 190, size: 28, ink: .muted, opacity: p)),
            .text(RecapText(string: "A quiet one.", x: 24, top: 232, size: 72, ink: .ink, opacity: p)),
            .rect(RecapRect(x: 24, y: 469, width: 345, height: 2, ink: .line, opacity: p)),
        ]
        // Apart, or a busy week piles into a blob. Closer when there are too many for the line.
        let week = quiet.before.sorted { $0.at < $1.at }
        let places = Self.spaced(week.map { 32 + $0.at * 329 },
                                 by: min(20, 329 / Double(max(1, week.count - 1))), endingBy: 361)
        for (mark, x) in zip(week, places) {
            items.append(.mark(RecapMark(x: x, y: 470, diameter: 14, border: 3, ink: .muted,
                                         fill: mark.approached ? .muted : nil, dotted: mark.late, opacity: p)))
        }
        if !quiet.before.isEmpty {
            items.append(.text(RecapText(string: "The seven days before", x: 24, top: 490, size: 13,
                                         ink: .muted, opacity: p, display: false, tracking: 0)))
        }
        return RecapFrame(glowY: 470, glow: 0.05, items: items, flood: nil, opacity: 1)
    }
}
