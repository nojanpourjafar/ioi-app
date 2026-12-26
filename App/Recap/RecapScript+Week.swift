// The finished week, drawn by the same script as a day. No imports, so it can be checked anywhere.

/// An entry and the local day it belongs to.
struct RecapDated: Sendable {
    var day: Int
    var entry: RecapEntry
}

/// A friend and what they posted.
struct RecapPerson: Sendable {
    var id, name: String
    var entries: [RecapDated]
}

struct RecapWeek: Sendable {
    struct Mark: Sendable {
        /// Where along the line, 0 to 1.
        var at: Double
        var approached, late: Bool
    }
    struct Row: Sendable {
        var label, spoken: String
        var marks: [Mark]
    }
    /// One row for each person, or else one for each of my seven days.
    var rows: [Row]
    var group: Bool
    var iois: Int { rows.reduce(0) { $0 + $1.marks.count } }
    var approaches: Int { rows.reduce(0) { $0 + $1.marks.filter(\.approached).count } }
}

extension RecapScript {
    private static let weekIntro = 1.2, rowsTop = 196.0, rowHeight = 64.0, onScreen = 7

    /// Nil when there is nothing to play. With no friend's post in the week it is my own seven days.
    /// - Parameter monday: the day number the week starts on.
    init?(week monday: Int, date: String, name: String, mine: [RecapDated], others: [RecapPerson] = [],
          blocked: Set<String> = []) {
        func inWeek(_ entries: [RecapDated]) -> [RecapDated] {
            entries.filter { $0.day >= monday && $0.day < monday + 7 }
        }
        func row(_ label: String, _ entries: [RecapDated], spoken: String,
                 at: (RecapDated) -> Double) -> RecapWeek.Row {
            let marks = entries.map {
                RecapWeek.Mark(at: at($0), approached: $0.entry.approached, late: $0.entry.late)
            }.sorted { $0.at < $1.at }
            let approaches = marks.filter(\.approached).count
            var said = "\(spoken): \(Self.many(marks.count, "IOI"))"
            if approaches > 0 { said += ", " + Self.many(approaches, "approach", "approaches") }
            return RecapWeek.Row(label: label, spoken: said, marks: marks)
        }

        let own = inWeek(mine)
        let friends = others.filter { !blocked.contains($0.id) }
            .map { RecapPerson(id: $0.id, name: $0.name, entries: inWeek($0.entries)) }
            .filter { !$0.entries.isEmpty }
            // By name, never by count: nobody comes first for doing more.
            .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
        let rows: [RecapWeek.Row]
        if friends.isEmpty {
            if own.isEmpty { return nil }
            let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
            rows = days.enumerated().map { index, day in
                row(day, own.filter { $0.day == monday + index }, spoken: day) { Self.hour(of: $0.entry) / 24 }
            }
        } else {
            let people = (own.isEmpty ? [] : [("You", own)]) + friends.map { ($0.name, $0.entries) }
            rows = people.map { person, entries in
                row(person, entries, spoken: person) { (Double($0.day - monday) + Self.hour(of: $0.entry) / 24) / 7 }
            }
        }
        let step = max(0.18, min(0.7, 5.6 / Double(rows.count)))
        self.beats = []
        self.date = date
        self.name = friends.isEmpty ? name : "Everyone"
        self.pull = Self.weekIntro + Double(rows.count) * step + 0.6
        self.settled = pull + 1.2
        self.total = max(8, settled + 2.8)
        self.week = RecapWeek(rows: rows, group: !friends.isEmpty)
    }

    func weekSummary(_ week: RecapWeek) -> String {
        var total = Self.many(week.iois, "IOI")
        if week.approaches > 0 { total += ", " + Self.many(week.approaches, "approach", "approaches") }
        let title = week.group ? "Last week, \(date), together" : "Your week, \(date)"
        // A day without marks is not read out.
        return "\(title): \(total). " + week.rows.filter { !$0.marks.isEmpty }.map(\.spoken).joined(separator: ". ") + "."
    }

    /// Rows arrive one at a time, then settle into one picture with the totals.
    func weekFrame(_ week: RecapWeek, at t: Double, exporting: Bool, reduceMotion rm: Bool) -> RecapFrame {
        func ease(_ x: Double, _ d: Double, _ curve: (Double) -> Double = Self.out) -> Double {
            rm ? (x >= 0 ? 1 : 0) : curve(Self.ramp(x, d))
        }
        let count = week.rows.count, a = week.approaches, n = week.iois, pull = self.pull
        let step = (pull - 0.6 - Self.weekIntro) / Double(count)
        func born(_ k: Int) -> Double { Self.weekIntro + Double(k) * step }
        let current = min(count - 1, max(0, Int((t - Self.weekIntro) / step)))
        // Past seven rows the list moves up, or with Reduce Motion turns a page.
        let page = current / Self.onScreen
        let scrolled = rm ? Double(page * Self.onScreen)
            : current < Self.onScreen ? 0
            : Double(current - Self.onScreen) + ease(t - born(current), min(step, 0.35), Self.io)
        // The end card holds every row between y 340 and 590.
        let spacing = min(48, 250 / Double(count))
        let first = 340 + (250 - spacing * Double(count)) / 2 + (spacing >= 34 ? 0 : spacing / 2)
        let settle = ease(t - pull, 0.7, Self.io)
        // The same beats as a day's end card. Reduce Motion drops the delays.
        func after(pull delay: Double) -> Double { t - pull - (rm ? 0 : delay) }
        let radius = after(pull: 0.3) >= 0 ? 900 * ease(after(pull: 0.3), 0.45, Self.io) : 0
        // The title leaves as the card arrives, so the light is never empty.
        let fade = 1 - ease(t - pull, 0.4) { $0 }

        func scene(lit: Bool) -> [RecapItem] {
            var items: [RecapItem] = []
            let ink: RecapInk = lit ? .base : .ink
            func text(_ string: String, _ x: Double, _ top: Double, _ size: Double, _ opacity: Double,
                      display: Bool = true, trailing: Bool = false, maxWidth: Double? = nil) {
                if opacity <= 0 { return }
                items.append(.text(RecapText(string: string, x: x, top: top, size: size, ink: ink,
                                             opacity: opacity, display: display, trailing: trailing,
                                             tracking: display ? -0.01 : 0, maxWidth: maxWidth)))
            }

            text(week.group ? "Last week" : "Your week", 24, 40, 96, fade)
            text(date, 24, 132, 28, fade)
            if lit {
                let p = ease(after(pull: 0.2), 0.7)
                text("IOI", 24, 24, 28, p)
                text(week.group ? date : "\(name) · \(date)", Self.width - 24, 32, 13, p,
                     display: false, trailing: true, maxWidth: 250)
                text(String(a > 0 ? a : n), 20, 60, 200, p)
                let noun = a > 0 ? (a == 1 ? "approach" : "approaches") : (n == 1 ? "IOI" : "IOIs")
                text(week.group ? noun + " together" : noun + " last week", 24, 244, 48,
                     ease(after(pull: 0.4), 0.4))
                if a > 0 { text(Self.many(n, "IOI"), 24, 606, 28, ease(after(pull: 0.6), 0.4)) }
                // The file is my seven days, whose last row ends by y 565.
                if exporting { items.append(Self.aboutLine(opacity: ease(after(pull: 0.6), 0.4), top: 574)) }
            }
            if week.group {
                let top = Self.mix(Self.rowsTop - 24, first - 50, settle)
                for (day, letter) in ["M", "T", "W", "T", "F", "S", "S"].enumerated() {
                    text(letter, 24 + Double(day) * 345 / 7, top, 13, ease(t - 0.6, 0.3), display: false)
                }
            }
            for (k, row) in week.rows.enumerated() {
                let age = t - born(k)
                if age < 0 { continue }
                let filmTop = Self.rowsTop + (Double(k) - scrolled) * Self.rowHeight
                // A row that has moved up under the title is gone until the end card.
                let above = rm ? (k >= page * Self.onScreen ? 1.0 : 0)
                    : Self.ramp(filmTop - (Self.rowsTop - 24), 24)
                // Rows that had scrolled away come back late, once the title has left.
                let back = rm ? settle : Self.ramp(t - pull - 0.35, 0.35)
                let opacity = Self.mix(above * ease(age, 0.3), 1, back)
                if opacity <= 0 { continue }
                let y = Self.mix(filmTop + 32, first + Double(k) * spacing, settle)
                let size = Self.mix(16, min(14, max(3, spacing * 0.6)), settle)
                // A name of 24 emoji is wider than the card.
                text(row.label, 24, y - Self.mix(30, 26, settle), 13,
                     opacity * (spacing >= 34 ? 1 : 1 - settle), display: false, maxWidth: 345)
                items.append(.rect(RecapRect(x: 24, y: y - 1, width: 345, height: 2,
                                             ink: lit ? .base : .line, opacity: opacity * (lit ? 0.5 : 1))))
                let grown = Self.pop(ease(age, 0.35) { $0 })
                for mark in row.marks {
                    let colour: RecapInk = mark.approached && !lit ? .accent : ink
                    let d = size * grown
                    items.append(.mark(RecapMark(x: 32 + mark.at * 329, y: y, diameter: d,
                                                 border: min(3, d / 4), ink: colour,
                                                 fill: mark.approached ? colour : nil,
                                                 dotted: mark.late && d >= 12, opacity: opacity)))
                }
            }
            return items
        }

        let cut = t >= pull ? pull : Self.weekIntro + Double(page * Self.onScreen) * step
        return RecapFrame(
            glowY: 360, glow: 0.08, items: scene(lit: false),
            flood: radius > 0
                ? RecapFlood(x: 196, y: 440, radius: radius, ink: a > 0 ? .accent : .ink, items: scene(lit: true))
                : nil,
            opacity: rm && t < settled && t >= Self.weekIntro ? Self.ramp(t - cut, 0.2) : 1)
    }
}
