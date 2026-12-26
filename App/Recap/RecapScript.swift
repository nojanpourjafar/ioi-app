// Everything the recap shows, as a function of time. No imports, so it can be checked anywhere.
// Canvas units are points on a 393 x 699 frame.

/// What the recap knows about one entry. It deliberately has no field for a selfie,
/// a contact, a source or a heart rate.
struct RecapEntry: Equatable, Sendable {
    var id: String
    var occurredAt, utcOffset: Int
    var approached, late: Bool
}

enum RecapInk: Equatable, Sendable { case base, ink, muted, line, accent }

struct RecapText: Equatable, Sendable {
    var string: String
    var x, top, size: Double
    var ink: RecapInk
    var opacity: Double
    /// Condensed display face, or the system face for small captions.
    var display = true
    /// `x` is the right edge.
    var trailing = false
    var scale = 1.0
    /// Where scaling is anchored, as a fraction of the line box height.
    var anchorY = 0.0
    var dy = 0.0
    var tracking = -0.01
    /// Figures of equal width, for a clock that is running.
    var tabular = false
    /// Text wider than this shrinks to fit.
    var maxWidth: Double?
}

struct RecapRect: Equatable, Sendable {
    var x, y, width, height: Double
    var ink: RecapInk
    var opacity: Double
}

struct RecapMark: Equatable, Sendable {
    var x, y, diameter, border: Double
    var ink: RecapInk
    var fill: RecapInk?
    var dotted: Bool
    var opacity: Double
}

enum RecapItem: Equatable, Sendable {
    case text(RecapText)
    case rect(RecapRect)
    case mark(RecapMark)
    /// Where the player may show the user's own selfie for this entry.
    case selfie(id: String, opacity: Double)
}

/// A circle of light that covers what is under it and carries its own copy of the scene.
struct RecapFlood: Equatable, Sendable {
    var x, y, radius: Double
    var ink: RecapInk
    var items: [RecapItem]
}

struct RecapFrame: Equatable, Sendable {
    /// Centre height and strength of the warm light behind the line.
    var glowY, glow: Double
    var items: [RecapItem]
    var flood: RecapFlood?
    /// Opacity of the whole picture: the Reduce Motion cross-fade.
    var opacity: Double
}

struct RecapScript: Sendable {
    struct Beat: Sendable {
        var id: String
        /// Hours since 04:00, when a day starts.
        var hour: Double
        var approached, late: Bool
        var start = 0.0, length = 0.0, travel = 0.0, land = 0.0, lineY = 0.0
    }

    static let width = 393.0, height = 699.0
    static let about = "IOI: a look or a smile. Mine, played back."
    /// The lowest thing on the end card: the hour labels under its line.
    private static let cardBottom = 645.0
    private static let intro = 1.6, pullBack = 1.2, minHold = 2.8
    private static let wide = 14.4, near = 120.0, endLineY = 610.0, nightY = 668.0
    private static let logNearOverWide = 2.1202635362000911

    let beats: [Beat]
    /// "Thu 24 Dec" and the person's display name.
    let date, name: String
    let pull, settled, total: Double
    var approaches: Int { beats.filter(\.approached).count }
    /// Set when this plays a week instead of a day. It then has no beats.
    var week: RecapWeek? = nil
    /// Set for a day with nothing on it. It has no beats either.
    var quiet: RecapQuiet? = nil

    /// Nil when there is nothing to play.
    init?(entries: [RecapEntry], date: String, name: String) {
        if entries.isEmpty { return nil }
        var beats = entries.map { entry in
            Beat(id: entry.id, hour: Self.hour(of: entry),
                        approached: entry.approached, late: entry.late)
        }.sorted { $0.hour < $1.hour }
        // Never under a second, or a full day's marks are gone before they can be read.
        let unit = min(1.8, max(1, 8.4 / beats.reduce(0) { $0 + ($1.approached ? 1.5 : 1) }))
        var t = Self.intro
        for i in beats.indices {
            beats[i].start = t
            beats[i].length = unit * (beats[i].approached ? 1.5 : 1)
            beats[i].travel = min(0.5, beats[i].length * 0.35)
            beats[i].land = t + beats[i].travel
            beats[i].lineY = beats[i].approached ? 560 : i % 2 == 1 ? 250 : 470
            t += beats[i].length
        }
        self.beats = beats
        self.date = date
        self.name = name
        pull = t
        settled = t + Self.pullBack
        total = settled + max(Self.minHold, 8 - settled)
    }

    // MARK: What the player needs besides the picture

    /// Where the canvas sits in a view. It scales to fit, and further if needed to keep
    /// the end card clear of `foot`, the height the buttons take. Short screens have no
    /// island to clear, so they drop the space above.
    static func layout(width viewWidth: Double, height viewHeight: Double, top: Double,
                       foot: Double) -> (scale: Double, left: Double, top: Double) {
        let top = viewHeight < 700 ? 0 : top
        let scale = min(viewWidth / width, (viewHeight - top) / height,
                        (viewHeight - top - foot) / cardBottom)
        return (scale, (viewWidth - width * scale) / 2, top)
    }

    /// The end-card buttons fade in once the card has settled.
    func actionsOpacity(at t: Double) -> Double { Self.ramp(t - (settled + 0.4), 0.25) }

    func landed(at t: Double, reduceMotion: Bool) -> Int {
        beats.filter { t >= (reduceMotion ? $0.start : $0.land) }.count
    }

    /// The one VoiceOver sentence.
    var summary: String {
        if let week { return weekSummary(week) }
        if quiet != nil { return "Recap: a quiet one." }
        let n = beats.count, a = approaches
        let approached = a > 0 ? Self.many(a, "approach", "approaches") + ", " : ""
        return "Recap: \(Self.many(n, "IOI")), \(approached)\(Self.many(n + 3 * a, "point"))."
    }

    // MARK: Picture

    /// For someone who is sent the file and has never heard of IOI. It ends above y 608, clear of the
    /// bottom 250 of 1920 pixels that story apps cover.
    static func aboutLine(opacity: Double, top: Double) -> RecapItem {
        .text(RecapText(string: about, x: 24, top: top, size: 13, ink: .base, opacity: opacity,
                        display: false, tracking: 0))
    }

    /// - Parameter exporting: the shared file, which never has a place for a selfie.
    func frame(at t: Double, exporting: Bool = false, reduceMotion rm: Bool = false) -> RecapFrame {
        if let week { return weekFrame(week, at: t, exporting: exporting, reduceMotion: rm) }
        if let quiet { return quietFrame(quiet, at: t, reduceMotion: rm) }
        let n = beats.count, a = approaches, pull = self.pull
        func ease(_ x: Double, _ d: Double, _ curve: (Double) -> Double = Self.out) -> Double {
            rm ? (x >= 0 ? 1 : 0) : curve(Self.ramp(x, d))
        }
        let i = beats.lastIndex { t >= $0.start } ?? -1
        let cur = i >= 0 ? beats[i] : nil
        let prev = i > 0 ? beats[i - 1] : nil
        let afterApproach = prev?.approached == true
        let landed = landed(at: t, reduceMotion: rm)

        // Camera: centre hour, points per hour, line height.
        var centre = 12.0, perHour = Self.wide, y = 470.0
        let lead = beats[0].hour - 1.5
        let zoom = ease(t - 0.7, Self.intro - 0.7, Self.io)
        if t < Self.intro && !rm {
            centre = Self.mix(12, lead, zoom)
            perHour = Self.wide * Self.exp(Self.logNearOverWide * zoom)
        }
        if let cur {
            let p = ease(t - cur.start, cur.travel, Self.io)
            centre = Self.mix(prev?.hour ?? lead, cur.hour, p)
            perHour = Self.near
            y = Self.mix(prev?.lineY ?? 470, cur.lineY, p)
        }
        if t >= pull {
            let p = ease(t - pull, 0.7, Self.io), last = beats[n - 1]
            centre = Self.mix(last.hour, 12, p)
            perHour = Self.near * Self.exp(-Self.logNearOverWide * p)
            y = Self.mix(last.lineY, Self.endLineY, p)
        }

        // Light floods out of an approach mark and drains back before a quieter beat.
        var radius = 0.0, floodY = y, floodInk: RecapInk = a > 0 ? .accent : .ink
        if let cur, cur.approached, t < pull {
            radius = afterApproach ? 900 : 900 * ease(t - cur.land, 0.35)
            floodInk = .accent
        } else if let cur, let prev, prev.approached, t < pull {
            radius = 900 * (1 - ease(t - cur.start, 0.25, Self.io))
            floodY = prev.lineY
            floodInk = .accent
        }
        // Time since the pull-back began, less a delay that Reduce Motion drops.
        func after(pull delay: Double) -> Double { t - pull - (rm ? 0 : delay) }
        if t >= pull {
            if beats[n - 1].approached {
                radius = 900
                floodY = beats[n - 1].lineY
            } else {
                radius = 900 * ease(after(pull: 0.3), 0.45, Self.io)
                floodY = y
            }
        }

        // The same scene twice: on the dark, and in base colour on the light.
        func scene(lit: Bool) -> [RecapItem] {
            var items: [RecapItem] = []
            let ink: RecapInk = lit ? .base : .ink
            func text(_ string: String, _ top: Double, _ size: Double, _ opacity: Double = 1,
                      _ change: (inout RecapText) -> Void = { _ in }) {
                var value = RecapText(string: string, x: 24, top: top, size: size, ink: ink, opacity: opacity)
                change(&value)
                items.append(.text(value))
            }
            func caption(_ string: String, _ x: Double, _ top: Double, _ opacity: Double,
                         _ colour: RecapInk, trailing: Bool = false, maxWidth: Double? = nil) {
                text(string, top, 13, opacity) {
                    $0.x = x
                    $0.ink = colour
                    $0.display = false
                    $0.trailing = trailing
                    $0.tracking = 0
                    $0.maxWidth = maxWidth
                }
            }
            func mark(_ x: Double, _ y: Double, _ d: Double, _ beat: Beat) {
                let colour: RecapInk = beat.approached && !lit ? .accent : ink
                items.append(.mark(RecapMark(x: x, y: y, diameter: d, border: max(3, d * 0.11),
                                             ink: colour, fill: beat.approached ? colour : nil,
                                             dotted: beat.late, opacity: 1)))
            }
            func line(_ x0: Double, _ x1: Double, _ y: Double, _ opacity: Double = 1) {
                items.append(.rect(RecapRect(x: x0, y: y - 1, width: max(0, x1 - x0), height: 2,
                                             ink: lit ? .base : .line, opacity: opacity)))
            }
            func x(_ hour: Double) -> Double { 196 + (hour - centre) * perHour }

            /// The clock and words of one beat, all of it at `fade`.
            func words(_ beat: Beat, fade: Double = 1) {
                let p = ease(t - (rm ? beat.start : beat.land), 0.3)
                let shown = Self.clock(Self.mix(prev?.hour ?? lead, beat.hour,
                                                ease(t - beat.start, beat.travel, Self.io)))
                let rise = 14 * (1 - p)
                let running = !rm && t < beat.land
                if beat.approached {
                    // The flood carries the words; the clock underneath keeps sweeping.
                    text(shown, 96, 176, fade) { $0.tabular = running }
                    if lit || rm {
                        text("Said hello", 268, 88, p * fade) { $0.dy = rise }
                        if !exporting { items.append(.selfie(id: beat.id, opacity: p * fade)) }
                    }
                } else {
                    let top = beat.lineY > 400 ? 176.0 : 356
                    // The line moves to its new height first, so it does not strike through the clock.
                    let wait = prev == nil ? 0 : beat.travel / 2
                    let shownAt = rm ? 1 : Self.ramp(t - beat.start - wait, beat.travel - wait)
                    text(shown, top, 160, shownAt * fade) { $0.tabular = running }
                    text(beat.late ? "IOI, added late" : "IOI", top + 152, 56, p * fade) { $0.dy = rise }
                }
            }

            if after(pull: 0.2) >= 0 && lit { // end card
                let p = ease(after(pull: 0.2), 0.7)
                text("IOI", 32, 28, p)
                // 250 leaves room for "IOI" on the left.
                caption("\(name) · \(date)", Self.width - 24, 40, p, ink, trailing: true, maxWidth: 250)
                text(String(a > 0 ? a : n), 66, 460, p) {
                    // The figure has a wider side bearing than the words under it.
                    $0.x = 14
                    $0.scale = Self.mix(1.14, 1, p)
                    $0.anchorY = 0.6
                    $0.tracking = -0.03
                }
                let noun = a > 0 ? (a == 1 ? "approach" : "approaches") : (n == 1 ? "IOI" : "IOIs")
                // In the file the words move up, to give the line about IOI air above the day.
                let lift = exporting ? 24.0 : 0
                text(noun, 450 - lift, 96, ease(after(pull: 0.4), 0.4))
                text((a > 0 ? Self.many(n, "IOI") + " · " : "") + Self.many(n + 3 * a, "point"),
                     556 - lift, 28, ease(after(pull: 0.6), 0.4))
                if exporting { items.append(Self.aboutLine(opacity: ease(after(pull: 0.6), 0.4), top: 570)) }
            }
            if t < Self.intro { // opening
                let o = 1 - ease(t - 1.25, 0.35)
                text(date, 190, 28, o)
                text("Your day", 232, 128, o) {
                    $0.scale = 1 + 0.08 * zoom
                    $0.anchorY = 1
                }
            }
            let nearness = Self.ramp((perHour - Self.wide) / (Self.near - Self.wide), 1)
            let night = Self.spread(beats)
            if t < pull {
                // Past the canvas, to reach the edges of a phone where it is scaled down.
                line(max(-48, x(0)),
                     min(Self.width + 48, t < 0.7 && !rm ? Self.mix(x(0), x(24), ease(t, 0.7)) : x(24)), y)
                for hour in 0...24 {
                    let hx = x(Double(hour))
                    if !(nearness > 0 && hx > -48 && hx < Self.width + 48) { continue }
                    items.append(.rect(RecapRect(x: hx, y: y + 10, width: 2, height: 8,
                                                 ink: ink, opacity: nearness * 0.5)))
                    // No label under the big mark, which would cut it in half.
                    if hour % 3 == 0 && !(cur != nil && abs(hx - 196) < 60) {
                        caption(Self.two((hour + 4) % 24), hx - 7, y + 22, nearness * 0.75, ink)
                    }
                }
                for (k, beat) in beats.enumerated() {
                    let born = rm ? beat.start : beat.land
                    if t < born { continue }
                    // Minutes apart, an earlier mark would sit inside the big one like a target.
                    if let cur, k < i, t >= (rm ? cur.start : cur.land),
                       abs(x(beat.hour) - x(cur.hour)) < 39 { continue }
                    var d = 18.0
                    if k == i {
                        d = Self.mix(18, 96, Self.pop(ease(t - born, 0.35) { $0 }))
                    } else if k == i - 1, let cur {
                        d = Self.mix(18, 96, 1 - ease(t - cur.start, cur.travel, Self.io))
                    }
                    mark(x(beat.hour), y, d, beat)
                    let ripple = Self.ramp(t - born, 0.7)
                    if k == i && !rm && ripple < 1 {
                        items.append(.mark(RecapMark(x: x(beat.hour), y: y,
                                                     diameter: 96 + 130 * Self.out(ripple), border: 2,
                                                     ink: ink, fill: nil, dotted: false,
                                                     opacity: 1 - ripple)))
                    }
                }
                if let cur { words(cur) }
                // The night so far, collecting along the bottom.
                if landed > 0 {
                    line(24, 369, Self.nightY, 0.6)
                    for k in 0..<landed { mark(night[k], Self.nightY, 14, beats[k]) }
                }
            } else {
                // The last words leave as the card arrives, so the light is never empty.
                let fade = 1 - ease(t - pull, 0.3) { $0 }
                if let cur, fade > 0 { words(cur, fade: fade) }
                let p = ease(t - pull, 0.7, Self.io)
                line(max(-48, x(0)), min(Self.width + 48, x(24)), y)
                for (cx, label) in [(24.0, "04"), (189, "16"), (355, "04")] {
                    caption(label, cx, y + 14, p, lit ? .base : .muted)
                }
                for (k, beat) in beats.enumerated() {
                    mark(Self.mix(x(beat.hour), night[k], p), y, Self.mix(k == n - 1 ? 96 : 18, 18, p), beat)
                }
            }
            return items
        }

        // Reduce Motion: hard cuts, softened by a short cross-fade per beat.
        let since = t < pull && cur?.approached == true && afterApproach
            ? 1 : t - (t >= pull ? pull : cur?.start ?? 0)
        return RecapFrame(
            glowY: y,
            glow: 0.05 + 0.13 * Double(landed) / Double(n),
            items: scene(lit: false),
            flood: radius > 0
                ? RecapFlood(x: 196, y: floodY, radius: radius, ink: floodInk, items: scene(lit: true))
                : nil,
            opacity: rm && t < settled ? Self.ramp(since, 0.2) : 1)
    }

    // MARK: Maths

    /// Marks on the full-day line, 20 apart so a busy hour stays countable. Closer past 18, so all stay on it.
    static func spread(_ beats: [Beat]) -> [Double] {
        spaced(beats.map { 196 + ($0.hour - 12) * wide },
               by: min(20, 345 / Double(max(1, beats.count - 1))), endingBy: 369)
    }

    /// Places in order, each pushed at least `gap` past the one before, then pulled back inside `end`.
    static func spaced(_ places: [Double], by gap: Double, endingBy end: Double) -> [Double] {
        var x = places
        for i in x.indices.dropFirst() { x[i] = max(x[i], x[i - 1] + gap) }
        var limit = end
        for i in x.indices.reversed() {
            x[i] = min(x[i], limit)
            limit = x[i] - gap
        }
        return x
    }

    /// Hours since 04:00 local, when a day starts.
    static func hour(of entry: RecapEntry) -> Double {
        let seconds = (entry.occurredAt + entry.utcOffset - 4 * 3600) % 86400
        return Double((seconds + 86400) % 86400) / 3600
    }

    static func ramp(_ x: Double, _ d: Double) -> Double { min(1, max(0, x / d)) }
    static func out(_ p: Double) -> Double { 1 - (1 - p) * (1 - p) * (1 - p) }
    static func io(_ p: Double) -> Double {
        if p < 0.5 { return 4 * p * p * p }
        let q = -2 * p + 2
        return 1 - q * q * q / 2
    }
    static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

    // The standard library has no sin or exp without an import; these series are
    // accurate to well under a thousandth of a point over the ranges used here.
    static func pop(_ p: Double) -> Double {
        let v = (p - 0.5) * Double.pi, s = v * v
        let sine = 1 - s / 2 * (1 - s / 12 * (1 - s / 30 * (1 - s / 56 * (1 - s / 90))))
        return p + 0.18 * sine
    }
    private static func exp(_ v: Double) -> Double {
        var term = 1.0, sum = 1.0
        for k in 1...10 {
            term *= v / 8 / Double(k)
            sum += term
        }
        let squared = sum * sum, fourth = squared * squared
        return fourth * fourth
    }

    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : String(n) }
    private static func clock(_ hour: Double) -> String {
        let h = (hour + 4).truncatingRemainder(dividingBy: 24)
        return two(Int(h)) + ":" + two(Int((h - Double(Int(h))) * 60 + 1e-6))
    }
    static func many(_ n: Int, _ one: String, _ plural: String? = nil) -> String {
        "\(n) \(n == 1 ? one : plural ?? one + "s")"
    }
}
