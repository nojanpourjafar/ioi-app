import SwiftUI

/// Tokens from the app's theme. The watch background is pure black.
enum Theme {
    static let base = Color(red: 0x0D / 255, green: 0x10 / 255, blue: 0x12 / 255)
    static let ink = Color(red: 0xEC / 255, green: 0xF1 / 255, blue: 0xF0 / 255)
    static let muted = Color(red: 0x9B / 255, green: 0xA6 / 255, blue: 0xAB / 255)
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
        configuration.label
            .font(Theme.display(28, relativeTo: .title2))
            .foregroundStyle(Theme.base)
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 32))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct LineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.bold())
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
