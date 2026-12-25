import SwiftUI
import WidgetKit

/// Design tokens (design/theme.css). Nothing outside this file names a colour or a font.
extension Color {
    init(token hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    static let base = Color(token: 0x0D1012)
    static let surface = Color(token: 0x171C1F)
    static let ink = Color(token: 0xECF1F0)
    static let muted = Color(token: 0xADB8BD)
    static let flare = Color(token: 0xFF7A45)
    static let danger = Color(token: 0xFF9C9C)
    static let edge = Color(token: 0x5E686E)
    static let divider = Color(token: 0x232A2E)
}

extension Font {
    private static func display(_ size: CGFloat, _ style: TextStyle, light: Bool = false) -> Font {
        .custom(light ? "SofiaSansExtraCondensed-Light" : "SofiaSansExtraCondensed-Bold", size: size, relativeTo: style)
    }

    static let hero = display(160, .largeTitle)
    static let heroQuiet = display(160, .largeTitle, light: true)
    static let number = display(96, .largeTitle)
    static let numberQuiet = display(96, .largeTitle, light: true)
    static let head = display(44, .title)
    static let headQuiet = display(44, .title, light: true)
    static let title = display(28, .title2)
}

extension View {
    /// Hero and number figures stop growing at about 1.3x.
    /// A figure that stands alone and large can pass `tabular: false`; equal-width digits leave gaps in it.
    func figure(_ font: Font, tabular: Bool = true) -> some View {
        self.font(tabular ? font.monospacedDigit() : font).lineLimit(1).minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension Animation {
    /// The one speed for things that move on screen.
    static let quick = Animation.snappy(duration: 0.3)
}

private struct Motion<Value: Equatable>: ViewModifier {
    let value: Value
    let animation: Animation
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// Animates what changes with `value`; with Reduce Motion it just changes.
    func motion(_ value: some Equatable, _ animation: Animation = .quick) -> some View {
        modifier(Motion(value: value, animation: animation))
    }
}

struct AppButton: ButtonStyle {
    enum Kind { case primary, flare, secondary, quiet, destructive }
    var kind: Kind = .primary
    var compact = false
    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        let fill: Color = switch kind {
        case .primary: .ink
        case .flare: .flare
        case .destructive: .danger
        case .secondary, .quiet: .base
        }
        let text: Color = switch kind {
        case .secondary: .ink
        // A small button beside text must not look like a caption.
        case .quiet: compact ? .ink : .muted
        default: .base
        }
        let outlined = !isEnabled || kind == .secondary
        configuration.label
            .font(kind == .quiet ? .body : .body.bold())
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? text : .muted)
            .padding(.horizontal, kind == .quiet && compact ? 0 : 16)
            .padding(.vertical, 8)
            .frame(minWidth: 44, maxWidth: compact ? nil : .infinity,
                   minHeight: compact || kind == .quiet ? 44 : 56)
            .background(!isEnabled ? .base : (kind == .quiet || kind == .secondary ? .clear : fill), in: shape)
            .overlay { if outlined && kind != .quiet { shape.strokeBorder(Color.edge, lineWidth: 1) } }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == AppButton {
    static func app(_ kind: AppButton.Kind = .primary, compact: Bool = false) -> AppButton {
        AppButton(kind: kind, compact: compact)
    }
}

/// One entry on the day line.
struct DayMark: Codable, Equatable {
    /// Seconds since local midnight.
    let time: Int
    let approached: Bool
    let late: Bool

    init(occurredAt: Int, utcOffset: Int, approached: Bool, late: Bool) {
        time = ((occurredAt + utcOffset) % 86400 + 86400) % 86400
        self.approached = approached
        self.late = late
    }

    var clock: String { String(format: "%02d:%02d", time / 3600, time / 60 % 60) }
    /// Position on a line that runs from 04:00 to 04:00.
    var fraction: CGFloat { CGFloat((time + 20 * 3600) % 86400) / 86400 }
}

extension [DayMark] {
    /// Marks are told apart by their second, so of two at the same one the later in the list is drawn.
    var onePerTime: [DayMark] {
        Dictionary(map { ($0.time, $0) }, uniquingKeysWith: { _, new in new }).values.sorted { $0.time < $1.time }
    }
}

/// Ring = IOI, filled = approached, dotted = added late.
struct DayMarkShape: View {
    let approached: Bool
    let late: Bool
    var size: CGFloat = 16
    @Environment(\.widgetRenderingMode) var rendering

    var body: some View {
        ZStack {
            // A tinted widget flattens colours, so only an approach may be filled there.
            Circle().fill(approached ? Color.flare : rendering == .fullColor ? Color.base : .clear)
            Circle().strokeBorder(approached && !late ? Color.flare : Color.ink,
                                  style: StrokeStyle(lineWidth: 3, dash: late ? [2, 2] : []))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct DayLine: View {
    let marks: [DayMark]
    var axis = false
    /// Who or when, spoken first: "Today".
    var label = "Today"
    /// The time of a mark that has just been made: drawn twice the size, with a ripple as it lands.
    var highlight: Int? = nil
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let middle = geometry.size.height / 2
                Rectangle().fill(Color.edge)
                    .frame(height: 2)
                    .position(x: geometry.size.width / 2, y: middle)
                // By time, so a mark that is added or removed is the only one that moves.
                ForEach(marks.onePerTime, id: \.time) { mark in
                    let x = 8 + mark.fraction * (geometry.size.width - 16)
                    if mark.time == highlight && !reduceMotion {
                        Ripple().position(x: x, y: middle)
                    }
                    DayMarkShape(approached: mark.approached, late: mark.late, size: mark.time == highlight ? 32 : 16)
                        .position(x: x, y: middle)
                        // Lands from larger, around its own spot. Only seen inside an animation.
                        .transition(.scale(scale: 2.5, anchor: UnitPoint(x: x / max(geometry.size.width, 1), y: 0.5))
                            .combined(with: .opacity))
                }
            }
            .frame(height: highlight == nil ? 24 : 40)
            if axis {
                HStack {
                    Text("04")
                    Spacer()
                    Text("16")
                    Spacer()
                    Text("04")
                }
                .font(.footnote)
                .foregroundStyle(Color.muted)
            }
        }
        // The audit wants 44 pt of anything VoiceOver can land on.
        .frame(minHeight: 44)
        // Without it VoiceOver's box is only as tall as the marks.
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let approaches = marks.filter(\.approached).count
        let times = marks.sorted { $0.fraction < $1.fraction }.map {
            $0.clock + ($0.approached ? " approached" : "") + ($0.late ? " added late" : "")
        }
        let summary = "\(label): \(counted(marks.count, "IOI")), \(counted(approaches, "approach", "approaches"))."
        return times.isEmpty ? summary : "\(summary) \(times.joined(separator: ", "))."
    }
}

/// One ring that spreads and fades, as a mark landing in the recap does.
private struct Ripple: View {
    @State private var spread = false

    var body: some View {
        Circle().strokeBorder(Color.ink, lineWidth: 1)
            .frame(width: 32, height: 32)
            .scaleEffect(spread ? 2.4 : 1)
            .opacity(spread ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 0.7)) { spread = true } }
    }
}

func counted(_ count: Int, _ one: String, _ many: String? = nil) -> String {
    "\(count) \(count == 1 ? one : many ?? one + "s")"
}
