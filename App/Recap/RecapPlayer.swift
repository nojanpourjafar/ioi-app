import IOIWire
import SwiftUI

/// The full-screen recap. Tap skips to the end card, swipe down or the VoiceOver
/// escape closes. Posting and sharing belong to the caller.
struct RecapPlayer: View {
    private let script: RecapScript
    private let selfies: [IOIID: Image]
    private let onPost, onShare: (() -> Void)?
    private let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var finished = false
    /// The last mark that landed during playback, for its haptic. Zero is none.
    @State private var landed = 0

    /// - Parameters:
    ///   - selfies: the user's own, by entry. Shown here only, never exported.
    ///   - onPost: nil hides the button, as for a friend's recap. Likewise `onShare`.
    init(script: RecapScript, selfies: [IOIID: Image] = [:], onPost: (() -> Void)? = nil,
         onShare: (() -> Void)? = nil, onClose: @escaping () -> Void) {
        self.script = script
        self.selfies = selfies
        self.onPost = onPost
        self.onShare = onShare
        self.onClose = onClose
    }

    var body: some View {
        TimelineView(.animation(paused: finished)) { timeline in
            let t = finished ? script.total : max(0, start.map { timeline.date.timeIntervalSince($0) } ?? 0)
            let now = script.landed(at: t, reduceMotion: reduceMotion)
            let actions = script.actionsOpacity(at: t)
            ZStack(alignment: .bottom) {
                RecapFrameView(state: script.frame(at: t, reduceMotion: reduceMotion), top: 44,
                               selfies: Dictionary(uniqueKeysWithValues: selfies.map { ($0.key.raw, $0.value) }))
                    .contentShape(Rectangle())
                    .onTapGesture { finished = true }
                    .accessibilityElement()
                    .accessibilityLabel(script.summary)
                    .accessibilityAction { finished = true }
                if actions > 0 {
                    buttons.opacity(actions)
                }
            }
            .onChange(of: now) { _, new in
                // Skipping jumps to the end without a burst of haptics.
                if !finished { landed = new }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .gesture(DragGesture(minimumDistance: 24).onEnded { drag in
            if drag.translation.height > 80 && drag.translation.height > abs(drag.translation.width) {
                onClose()
            }
        })
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onClose() }
        .sensoryFeedback(trigger: landed) { _, new in
            guard new > 0 else { return nil }
            return .impact(weight: script.beats[new - 1].approached ? .medium : .light)
        }
        .onAppear {
            // Reduce Motion opens on the end card.
            if reduceMotion { finished = true } else { play() }
        }
        .task(id: start) {
            guard start != nil else { return }
            try? await Task.sleep(for: .seconds(script.total))
            if !Task.isCancelled { finished = true }
        }
    }

    private func play() {
        landed = 0
        finished = false
        start = .now
    }

    /// Only ever shown on the lit end card, so they are drawn in base colour.
    private var buttons: some View {
        VStack(spacing: 12) {
            if let onPost {
                button("Post to friends", filled: true) { onPost() }
            }
            HStack(spacing: 12) {
                button("Replay", action: play)
                if let onShare {
                    button("Share") { onShare() }
                }
                button("Close") { onClose() }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
    }

    private func button(_ title: String, filled: Bool = false,
                        action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.bold())
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(filled ? RecapTheme.ink : RecapTheme.base)
                .background {
                    let shape = RoundedRectangle(cornerRadius: RecapTheme.radius)
                    if filled {
                        shape.fill(RecapTheme.base)
                    } else {
                        shape.strokeBorder(RecapTheme.base, lineWidth: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
