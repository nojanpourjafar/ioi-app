import SwiftUI

/// Tokens from the app's theme. The watch background is pure black.
enum Theme {
    static let base = Color(red: 0x0D / 255, green: 0x10 / 255, blue: 0x12 / 255)
    static let ink = Color(red: 0xEC / 255, green: 0xF1 / 255, blue: 0xF0 / 255)
    static let muted = Color(red: 0xAD / 255, green: 0xB8 / 255, blue: 0xBD / 255)
    static let accent = Color(red: 0xFF / 255, green: 0x7A / 255, blue: 0x45 / 255)
    static let danger = Color(red: 0xFF / 255, green: 0x9C / 255, blue: 0x9C / 255)
    static let line = Color(red: 0x5E / 255, green: 0x68 / 255, blue: 0x6E / 255)
    static let margin: CGFloat = 12

    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom("SofiaSansExtraCondensed-Bold", size: size, relativeTo: style)
    }
}

/// The accent fill is for logging only.
struct LogButtonStyle: ButtonStyle {
    var minHeight: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, minHeight: minHeight)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let minHeight: CGFloat
        @Environment(\.isLuminanceReduced) private var dimmed
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 32)
            configuration.label
                .font(Theme.display(28, relativeTo: .title2))
                .multilineTextAlignment(.center)
                .foregroundStyle(dimmed ? Theme.accent : Theme.base)
                .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity)
                // Always On: an outline in place of the large bright fill.
                .background {
                    if dimmed {
                        shape.strokeBorder(Theme.accent, lineWidth: 2)
                    } else {
                        shape.fill(Theme.accent)
                    }
                }
                .opacity(configuration.isPressed ? 0.7 : 1)
                // The face gives under the finger.
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}

struct LineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.bold())
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
