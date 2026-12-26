import AVFoundation
import Accessibility
import IOIWire
import SwiftUI

/// The full-screen recap. Tap skips to the end card, swipe down or the VoiceOver
/// escape closes. Posting and sharing belong to the caller.
struct RecapPlayer: View {
    private let script: RecapScript
    private let selfies: [IOIID: Image]
    private let onPost, onUnpost, onShare: (() -> Void)?
    private let shareTitle: String
    private let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @State private var start: Date?
    /// Set while the app is not active, so the film waits.
    @State private var paused: Date?
    /// What the buttons cover, so the end card can stay above them.
    @State private var foot: CGFloat = 0
    @State private var finished = false
    /// Just skipped: a second tap meant for the film must not land on "Post to friends".
    @State private var skipped = false
    /// The last mark that landed during playback, for its haptic. Zero is none.
    @State private var landed = 0
    @State private var sound: RecapSound?

    /// - Parameters:
    ///   - selfies: the user's own, by entry. Shown here only, never exported.
    ///   - onPost: nil hides the button, as for a friend's recap. Likewise `onShare`.
    ///   - onUnpost: for a day friends have some of. Beside `onPost` when entries were added since.
    init(script: RecapScript, selfies: [IOIID: Image] = [:], onPost: (() -> Void)? = nil,
         onUnpost: (() -> Void)? = nil, onShare: (() -> Void)? = nil, shareTitle: String = "Share", onClose: @escaping () -> Void) {
        self.script = script
        self.selfies = selfies
        self.onPost = onPost
        self.onUnpost = onUnpost
        self.onShare = onShare
        self.shareTitle = shareTitle
        self.onClose = onClose
    }

    var body: some View {
        TimelineView(.animation(paused: finished || paused != nil)) { timeline in
            let t = finished ? script.total
                : max(0, start.map { (paused ?? timeline.date).timeIntervalSince($0) } ?? 0)
            let now = script.landed(at: t, reduceMotion: reduceMotion)
            let actions = script.actionsOpacity(at: t)
            ZStack(alignment: .bottom) {
                RecapFrameView(state: script.frame(at: t, reduceMotion: reduceMotion), top: 44, foot: foot,
                               selfies: Dictionary(uniqueKeysWithValues: selfies.map { ($0.key.raw, $0.value) }))
                    .contentShape(Rectangle())
                    .onTapGesture { skip() }
                    .accessibilityElement()
                    .accessibilityLabel(script.summary)
                    // Voice Control needs something shorter than the summary.
                    .accessibilityInputLabels(finished ? [script.summary] : ["Skip", script.summary])
                    .accessibilityValue("\(script.name), \(script.date)")
                    // The end card has nothing left to skip, so it is not offered as a button.
                    .accessibilityAddTraits(finished ? [] : .isButton)
                    .accessibilityHint(finished ? "" : "Skips to the end.")
                    .accessibilityAction { skip() }
                // Laid out from the start so the canvas can be sized around them.
                // At the largest sizes they scroll, so that the card keeps the top of the screen.
                ViewThatFits(in: .vertical) {
                    buttons
                    ScrollView { buttons }.scrollBounceBehavior(.basedOnSize)
                }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 + 8 }
                    .containerRelativeFrame(.vertical, alignment: .bottom) { height, _ in height * 0.55 }
                    .opacity(actions)
                    .allowsHitTesting(actions > 0 && !skipped)
                    .accessibilityHidden(actions == 0)
            }
            // Replay vanishes while the film runs, taking VoiceOver's focus with it.
            .onChange(of: finished) {
                if finished && voiceOver { AccessibilityNotification.LayoutChanged().post() }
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
                close()
            }
        })
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .sensoryFeedback(trigger: landed) { _, new in
            guard new > 0 else { return nil }
            return .impact(weight: script.beats[new - 1].approached ? .medium : .light)
        }
        .onAppear {
            // Reduce Motion and VoiceOver open on the end card. Otherwise the film waits for the
            // cover to finish sliding up, so its first move is seen.
            sound = RecapSound(script, reduceMotion: reduceMotion)
            if reduceMotion || voiceOver {
                finished = true
                // Only the closing chord, and nothing over VoiceOver.
                if !voiceOver { sound?.play(from: script.resolveTime(reduceMotion: reduceMotion)) }
            } else {
                play(after: 0.3)
            }
        }
        .onDisappear { sound?.stop() }
        // Headphones pulled out: the tune must not carry on through the speaker.
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)) { note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { sound?.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                paused = paused ?? .now
                sound?.stop()
            } else if let since = paused {
                start = start?.addingTimeInterval(Date.now.timeIntervalSince(since))
                paused = nil
                if !finished, let start { sound?.play(from: Date.now.timeIntervalSince(start)) }
            }
        }
        .task(id: paused == nil ? start : nil) {
            guard paused == nil, let start else { return }
            try? await Task.sleep(for: .seconds(script.total - Date.now.timeIntervalSince(start)))
            if !Task.isCancelled { finished = true }
        }
    }

    private func play(after wait: TimeInterval = 0) {
        landed = 0
        finished = false
        paused = nil
        start = Date.now + wait
        sound?.play(from: -wait)
    }

    private func skip() {
        if finished { return }
        finished = true
        skipped = true
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            skipped = false
        }
        // Later than this the closing chord is already ringing.
        let chord = script.resolveTime(reduceMotion: reduceMotion)
        if let start, Date.now.timeIntervalSince(start) < chord { sound?.play(from: chord) }
    }

    private func close() {
        sound?.stop()
        onClose()
    }

    /// On the lit end card they are drawn in base colour; the quiet card is dark, so there in ink.
    private var colour: Color { script.quiet == nil ? Color.base : Color.ink }

    private var buttons: some View {
        VStack(spacing: 12) {
            if let onPost {
                button("Post to friends", filled: true) { onPost() }
            } else if let onShare {
                // With nothing to post, sharing is the main action.
                button(shareTitle, filled: true) { onShare() }
            }
            if let onUnpost {
                button("Unpost") { onUnpost() }
            }
            // Side by side while every word fits on one line with room inside its border.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { row(oneLine: true) }
                VStack(spacing: 12) { row(oneLine: false) }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
    }

    @ViewBuilder private func row(oneLine: Bool) -> some View {
        // A quiet card is still: there is nothing to replay.
        if script.quiet == nil {
            button("Replay", oneLine: oneLine) { play() }
        }
        if let onShare, onPost != nil {
            button(shareTitle, oneLine: oneLine) { onShare() }
        }
        button("Close", oneLine: oneLine) { close() }
    }

    private func button(_ title: String, filled: Bool = false, oneLine: Bool = false,
                        action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: oneLine, vertical: false)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(filled ? Color.ink : colour)
                .background {
                    let shape = RoundedRectangle(cornerRadius: RecapTheme.radius)
                    if filled {
                        shape.fill(Color.base)
                    } else {
                        shape.strokeBorder(colour, lineWidth: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
