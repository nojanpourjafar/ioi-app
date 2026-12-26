import Accessibility
import IOICore
import IOIPrivate
import IOIWire
import SwiftUI

/// A scrolling screen with its buttons at the bottom; everything scrolls when text is large.
struct Page<Content: View, Footer: View>: View {
    var spacing: CGFloat = 12
    var centred = false
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if centred { Spacer(minLength: 24) }
                    VStack(alignment: .leading, spacing: spacing) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 24)
                    VStack(spacing: 12) { footer }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The number pad has no key that closes it.
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle(Color.ink)
        // Scrolled content goes under the base colour, not under the clock.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(Color.base) }
        .background(Color.base.ignoresSafeArea())
    }
}

struct Heading: View {
    let text: String
    var font: Font = .head

    init(_ text: String, font: Font = .head) {
        self.text = text
        self.font = font
    }

    var body: some View {
        Text(text).font(font)
            // Only the 44 pt headings get too big to read at the largest sizes.
            .dynamicTypeSize(...(font == .head ? DynamicTypeSize.accessibility2 : .accessibility5))
            .accessibilityAddTraits(.isHeader)
    }
}

struct Muted: View {
    let text: String
    var font: Font = .body

    init(_ text: String, font: Font = .body) {
        self.text = text
        self.font = font
    }

    var body: some View {
        Text(text).font(font).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// The one surface box, for a notice.
struct Notice: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.body.bold())
            Muted(detail, font: .footnote)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// A list row with a hairline below it. Its parts stack at accessibility text sizes.
struct Line<Content: View>: View {
    @Environment(\.dynamicTypeSize) var textSize
    @ViewBuilder let content: Content

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(spacing: 0) {
            layout { content }
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                // A minimum height alone lets a tall row be squeezed until its text runs over the divider.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
            Rectangle().fill(Color.divider).frame(height: 1)
        }
    }
}

/// "21:14 Approached", one above the other when large text would break the word.
struct TimeAndWord: View {
    @Environment(\.dynamicTypeSize) var textSize
    let entry: Entry

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            Text(entry.mark.clock).font(.title).monospacedDigit()
            Text(entry.approached == .yes ? "Approached" : "IOI")
        }
    }
}

struct TwoLines: View {
    let title: String
    var detail = ""
    var bold = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(bold ? .bold : .regular)
            if !detail.isEmpty { Muted(detail, font: .footnote) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        // One swipe for the row, not one for each line.
        .accessibilityElement(children: .combine)
    }
}

struct Field: ViewModifier {
    var failed = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(failed ? Color.danger : Color.edge, lineWidth: 1)
            }
    }
}

extension View {
    func field(failed: Bool = false) -> some View { modifier(Field(failed: failed)) }
}

struct ErrorText: View {
    let text: String?
    // Not private: that would make the memberwise init private too.
    @State var shown = ""

    var body: some View {
        if let text {
            Text(text).font(.footnote).foregroundStyle(Color.danger).accessibilityIdentifier("error")
                // Spoken, or a button that failed seems to have done nothing.
                .onAppear {
                    shown = text
                    AccessibilityNotification.Announcement(text).post()
                }
                .onChange(of: text) { _, new in
                    shown = new
                    AccessibilityNotification.Announcement(new).post()
                }
                .onDisappear { shown = "" }
                .sensoryFeedback(trigger: shown) { _, new in new.isEmpty ? nil : .error }
        }
    }
}

/// For a check that answers at once: the same complaint twice changes nothing, so `ErrorText` stays quiet.
func sayAgain(_ message: String, if shown: String?) {
    if shown == message { AccessibilityNotification.Announcement(message).post() }
}

/// Text tabs with an underline, used for This week / All time and Instagram / Number.
struct Segments<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) var textSize
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        // One layout that changes shape: the audit reads `ViewThatFits` here as text that doesn't scale.
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 24))
        VStack(spacing: 0) {
            layout { tabs }
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Color.divider).frame(height: 1)
        }
    }

    private var tabs: some View {
        ForEach(options, id: \.0) { value, title in
            Button { selection = value } label: {
                // No `.fixedSize()`: the audit reads it as text that doesn't scale.
                Text(title)
                    .font(value == selection ? .body.bold() : .body)
                    .foregroundStyle(value == selection ? Color.ink : Color.muted)
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(value == selection ? Color.ink : Color.clear).frame(height: 2)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(value == selection ? .isSelected : [])
        }
    }
}

/// An optional 1 to 5, one tap; tapping the chosen one again takes it back. Never a step of its own.
struct AwkwardScale: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let question: String
    let detail: String
    let value: Int?
    /// Starts each button's identifier.
    let name: String
    let choose: (Int?) -> Void

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            Text(question).fixedSize(horizontal: false, vertical: true)
            layout {
                ForEach(Array(AwkwardnessBook.scale), id: \.self) { number in
                    Button { choose(value == number ? nil : number) } label: {
                        Text("\(number)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.app(value == number ? .primary : .secondary, compact: true))
                    .accessibilityLabel("\(number) out of 5")
                    .accessibilityAddTraits(value == number ? .isSelected : [])
                    .accessibilityIdentifier("\(name)\(number)")
                }
            }
            Muted(detail, font: .footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The guess, offered only while it can still be one.
struct ExpectedScale: View {
    @Environment(AppModel.self) private var model
    let entry: Entry
    /// Left open past the ten minutes: a tap would otherwise do nothing.
    @State var closed = false

    var body: some View {
        if closed {
            Muted("Too late to guess now: it counts in the first 10 minutes.", font: .footnote)
                .onAppear { announceResult("Too late to guess now") }
        } else if model.canGuess(entry) {
            let value = model.awkwardness(entry.id)?.expected
            AwkwardScale(question: "Haven't gone over? How awkward would it be?",
                         detail: value == nil ? "Optional. 1 not at all, 5 very. Stays on this iPhone."
                             : "Saved. Finish this from Today afterwards.",
                         value: value, name: "expected") {
                if !model.guess(entry.id, expected: $0) && !model.canGuess(entry) { closed = true }
            }
        }
    }
}

// MARK: - Words for days and times

extension AppModel {
    /// Over friends' data that may be old.
    var offlineNote: String {
        guard let at = socialUpdatedAt else { return "You're offline." }
        let offset = device.utcOffset(at: at)
        let clock = DayMark(occurredAt: at, utcOffset: offset, approached: false, late: false).clock
        // A bare time reads as today's.
        let day = dayNumber(at: at, utcOffset: offset)
        let time = day == today ? clock : "\(shortDate(day)), \(clock)"
        return "Last updated \(time). You're offline."
    }
}

extension Entry {
    var mark: DayMark {
        DayMark(occurredAt: occurredAt, utcOffset: utcOffset, approached: approached == .yes, late: isLate(self))
    }
}

extension SharedIOI {
    var mark: DayMark {
        DayMark(occurredAt: occurredAt, utcOffset: utcOffset, approached: approached,
                late: loggedAt - occurredAt > 600)
    }
}

/// "Today", "Yesterday" or "Sat 19 Dec" for a `dayNumber`, with the year once the date could be this year's too.
func dayName(_ day: Int, today: Int) -> String {
    switch today - day {
    case 0: "Today"
    case 1: "Yesterday"
    case 300...: "\(shortDate(day)) \(yearFormat.string(from: Date(timeIntervalSince1970: Double(day * 86400))))"
    default: shortDate(day)
    }
}

private let shortDateFormat = dateFormat("EEE d MMM")
private let yearFormat = dateFormat("yyyy")

private func dateFormat(_ pattern: String) -> DateFormatter {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(secondsFromGMT: 0)
    format.dateFormat = pattern
    return format
}

func shortDate(_ day: Int) -> String {
    shortDateFormat.string(from: Date(timeIntervalSince1970: Double(day * 86400)))
}
