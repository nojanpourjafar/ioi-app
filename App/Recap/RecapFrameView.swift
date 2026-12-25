import SwiftUI

/// The few design tokens the recap needs (design/theme.css). Swap for the shared theme here.
enum RecapTheme {
    static let base = Color(red: 13 / 255, green: 16 / 255, blue: 18 / 255)
    static let ink = Color(red: 236 / 255, green: 241 / 255, blue: 240 / 255)
    static let muted = Color(red: 155 / 255, green: 166 / 255, blue: 171 / 255)
    static let line = Color(red: 94 / 255, green: 104 / 255, blue: 110 / 255)
    static let accent = Color(red: 255 / 255, green: 122 / 255, blue: 69 / 255)
    static let displayFont = "SofiaSansExtraCondensed-Bold"
    static let radius: CGFloat = 12, photoRadius: CGFloat = 4

    static func colour(_ ink: RecapInk) -> Color {
        switch ink {
        case .base: base
        case .ink: self.ink
        case .muted: muted
        case .line: line
        case .accent: accent
        }
    }
}

/// Draws one `RecapFrame`, scaled to fit, with the background running to every edge.
/// The player and the export both use it. Canvas type is fixed artwork.
struct RecapFrameView: View {
    let state: RecapFrame
    /// Space above the canvas.
    var top: CGFloat = 0
    /// Height at the bottom that the end card must stay above.
    var foot: CGFloat = 0
    var selfies: [String: Image] = [:]

    var body: some View {
        Canvas { context, size in
            let fit = RecapScript.layout(width: Double(size.width), height: Double(size.height),
                                         top: Double(self.top), foot: Double(self.foot))
            let scale = CGFloat(fit.scale), left = CGFloat(fit.left), top = CGFloat(fit.top)
            let bleed = CGRect(x: -left / scale, y: -top / scale,
                               width: size.width / scale, height: size.height / scale)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RecapTheme.base))
            context.translateBy(x: left, y: top)
            context.scaleBy(x: scale, y: scale)
            context.opacity = state.opacity
            context.drawLayer { picture in
                drawGlow(picture, bleed)
                draw(state.items, in: picture)
                if let flood = state.flood {
                    var lit = picture
                    let r = CGFloat(flood.radius)
                    lit.clip(to: Path(ellipseIn: CGRect(x: CGFloat(flood.x) - r, y: CGFloat(flood.y) - r,
                                                        width: 2 * r, height: 2 * r)))
                    lit.fill(Path(bleed), with: .color(RecapTheme.colour(flood.ink)))
                    draw(flood.items, in: lit)
                }
            }
        }
    }

    /// An elliptical light, 420 by 360 from its centre.
    private func drawGlow(_ context: GraphicsContext, _ bleed: CGRect) {
        var glow = context
        glow.clip(to: Path(bleed))
        glow.translateBy(x: 196, y: CGFloat(state.glowY))
        glow.scaleBy(x: 1, y: 360.0 / 420.0)
        let colours = Gradient(colors: [RecapTheme.ink.opacity(state.glow), RecapTheme.ink.opacity(0)])
        glow.fill(Path(ellipseIn: CGRect(x: -420, y: -420, width: 840, height: 840)),
                  with: .radialGradient(colours, center: .zero, startRadius: 0, endRadius: 420))
    }

    private func draw(_ items: [RecapItem], in context: GraphicsContext) {
        for item in items {
            var layer = context
            switch item {
            case .text(let text):
                draw(text, in: layer)
            case .rect(let rect):
                layer.opacity *= rect.opacity
                layer.fill(Path(CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)),
                           with: .color(RecapTheme.colour(rect.ink)))
            case .mark(let mark):
                layer.opacity *= mark.opacity
                draw(mark, in: layer)
            case .selfie(let id, let opacity):
                guard let image = selfies[id] else { continue }
                let box = CGRect(x: 136, y: 352, width: 120, height: 150)
                layer.opacity *= opacity
                layer.clip(to: Path(roundedRect: box, cornerRadius: RecapTheme.photoRadius))
                let photo = layer.resolve(image)
                let fill = max(box.width / photo.size.width, box.height / photo.size.height)
                let size = CGSize(width: photo.size.width * fill, height: photo.size.height * fill)
                layer.draw(photo, in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                                             width: size.width, height: size.height))
            }
        }
    }

    private func draw(_ mark: RecapMark, in context: GraphicsContext) {
        let d = CGFloat(mark.diameter), border = CGFloat(mark.border)
        let box = CGRect(x: CGFloat(mark.x) - d / 2, y: CGFloat(mark.y) - d / 2, width: d, height: d)
        if let fill = mark.fill {
            context.fill(Path(ellipseIn: box), with: .color(RecapTheme.colour(fill)))
        }
        var style = StrokeStyle(lineWidth: border)
        if mark.dotted {
            // Round dots about two borders apart, a whole number of them around.
            let length = CGFloat.pi * (d - border)
            style.lineCap = .round
            style.dash = [0, length / max(6, (length / (2 * border)).rounded())]
        }
        context.stroke(Path(ellipseIn: box.insetBy(dx: border / 2, dy: border / 2)),
                       with: .color(RecapTheme.colour(mark.ink)), style: style)
    }

    /// Places text where the prototype's line boxes put it: `top` is the top of a box of
    /// 0.9 (display) or 1.45 (caption) times the size, with the glyphs centred in it.
    private func draw(_ text: RecapText, in context: GraphicsContext) {
        let size = CGFloat(text.size), top = CGFloat(text.top)
        let font: Font = text.display
            ? .custom(RecapTheme.displayFont, fixedSize: size)
            : .system(size: size)
        var words = Text(text.string).font(font)
        // Only the running clock needs figures of equal width; a date or a score reads spaced out with them.
        if text.string.contains(":") { words = words.monospacedDigit() }
        let resolved = context.resolve(words
            .tracking(CGFloat(text.tracking) * size)
            .foregroundStyle(RecapTheme.colour(text.ink)))
        let room = CGSize(width: 4000, height: 4000)
        // Line box, ascender and descender as multiples of the size.
        let (box, ascender, descender): (CGFloat, CGFloat, CGFloat) =
            text.display ? (0.9, 0.9, 0.3) : (1.45, 0.952, 0.241)
        let baseline = top + size * (box + ascender - descender) / 2
        var fit: CGFloat = 1, x = CGFloat(text.x)
        if text.trailing {
            let width = resolved.measure(in: room).width
            if let limit = text.maxWidth { fit = min(1, CGFloat(limit) / width) }
            x -= width * fit
        }

        var layer = context
        layer.opacity *= text.opacity
        let anchor = top + CGFloat(text.anchorY) * box * size
        layer.translateBy(x: x, y: anchor)
        layer.scaleBy(x: CGFloat(text.scale) * fit, y: CGFloat(text.scale) * fit)
        layer.translateBy(x: -x, y: -anchor + CGFloat(text.dy))
        layer.draw(resolved, at: CGPoint(x: x, y: baseline - resolved.firstBaseline(in: room)),
                   anchor: .topLeading)
    }
}
