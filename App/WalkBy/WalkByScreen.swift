#if WALK_BY
import Accessibility
import IOICore
import IOIWire
import SwiftUI
import WalkBy

/// Two people walk past each other and each presses. Only if both did do both iPhones show it.
struct WalkByScreen: View {
    @Environment(AppModel.self) var app
    @Environment(\.scenePhase) var scenePhase
    let close: () -> Void
    /// To the entry a match logged.
    let follow: (IOIID, Step) -> Void
    @State var walk: WalkByModel?
    @State var failed = false

    var body: some View {
        ZStack {
            if let walk {
                if let found = walk.found {
                    MatchPage(walk: walk, found: found, follow: follow).transition(.push(from: .trailing))
                } else {
                    PressPage(walk: walk, close: close).transition(.opacity)
                }
            } else if failed {
                Page(centred: true) {
                    Heading("Walk-by can't open", font: .title)
                    Muted("Unlock your iPhone, then try again.")
                } footer: {
                    Button("Close", action: close).buttonStyle(.app(.secondary))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .motion(walk?.found?.match.id)
        .sensoryFeedback(.success, trigger: walk?.matchCount ?? 0) { old, new in new > old }
        .onChange(of: walk?.found?.match.id) { AccessibilityNotification.ScreenChanged().post() }
        .onAppear {
            guard walk == nil else { return }
            walk = WalkByModel(app: app)
            failed = walk == nil
        }
        .onDisappear {
            walk?.stop()
            walk = nil
        }
        .onChange(of: scenePhase) { walk?.isInBackground = scenePhase == .background }
        // Signed out, or the server no longer says adult.
        .onChange(of: app.isAdult) { if !app.isAdult { close() } }
    }
}

private struct PressPage: View {
    @Environment(AppModel.self) private var app
    let walk: WalkByModel
    let close: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var ticked = false

    var body: some View {
        // Reading the engine redraws this on every tick, which keeps the countdown current.
        let engine = walk.engine
        Page {
            Button("Close", action: close).buttonStyle(.app(.quiet, compact: true))
            Heading("Walk-by")
            if !walk.isConfirmed {
                intro(engine)
            } else if engine.isOn {
                on(engine)
            } else {
                Muted("Off. Your iPhone isn't looking for anyone.")
                intro(engine)
            }
            ErrorText(text: walk.notice)
            if walk.isConfirmed {
                Tick(title: "Practice person", isOn: Bindable(walk).practiceOn)
                    .accessibilityIdentifier("practice")
                    .padding(.top, 12)
                Muted("For trying walk-by with one iPhone. Not a real person.", font: .footnote)
                matches(engine)
            }
        } footer: {
            if !walk.isConfirmed {
                Tick(title: "I am 18 or older", isOn: $ticked).accessibilityIdentifier("adult")
                Button("Continue") { walk.confirmAdult() }.buttonStyle(.app()).disabled(!ticked)
            } else if engine.isOn {
                Button("Switch off") { walk.send(.setOn(false)) }.buttonStyle(.app(.secondary))
            }
        }
        // It appears above the button, where VoiceOver would not notice it.
        .onChange(of: walk.bluetoothProblem) { _, problem in
            if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
        // Pinned like Log on Today: the list of matches must not push it off the screen as someone walks up.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if walk.isConfirmed {
                main(engine)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .background(Color.base)
                    .overlay(alignment: .top) { Rectangle().fill(Color.divider).frame(height: 1) }
            }
        }
    }

    @ViewBuilder private func main(_ engine: Engine) -> some View {
        if engine.isOn && walk.bluetoothRefused && !walk.practiceOn {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.app())
        } else if engine.isOn {
            press(engine)
        } else {
            Button("Switch on") { walk.send(.setOn(true)) }.buttonStyle(.app())
        }
    }

    private func intro(_ engine: Engine) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Two people walk past each other and each presses \"I like them\". If both did, both iPhones show it. If only one did, the other iPhone shows nothing.")
                .padding(.bottom, 12)
            Line { TwoLines(title: "A match shows", detail: "The same colour and word on both iPhones. Now and then only one shows it. No names are sent.") }
            Line { TwoLines(title: "Keep this screen open", detail: "Both of you. A locked iPhone matches no one. Walk-by switches off after \(Int(engine.tuning.autoOff / 60)) minutes.") }
            Line { TwoLines(title: "A press isn't aimed", detail: "If someone else near you presses too, you could match them. A nearby Bluetooth program could find out that you pressed.") }
        }
    }

    @ViewBuilder private func on(_ engine: Engine) -> some View {
        if let problem = walk.bluetoothProblem {
            Notice(title: "Walk-by can't hear anyone", detail: problem)
        }
        Muted(walk.practiceOn ? "Practice is on. Real people can't match you until it's off."
              : "Keep this screen open. A locked iPhone matches no one.")
        Muted(walk.pressRanOut ? WalkByModel.ranOut
              : "A press lasts \(Int(engine.tuning.pressWindow)) seconds. A press isn't aimed.")
        Muted("\(counted(engine.pressesLeft(at: Date()), "press", "presses")) left this hour", font: .footnote)
    }

    private func press(_ engine: Engine) -> some View {
        var label = "I like them"
        if let until = engine.pressUntil {
            label = engine.pressMatched ? "Matched" : "Pressed. \(max(0, Int(until.timeIntervalSinceNow.rounded(.up))))"
        }
        return Button { walk.send(.press) } label: {
            Text(label).monospacedDigit()
        }
        .buttonStyle(.app())
        // Without Bluetooth a press would only use one up. The practice person doesn't need it.
        .disabled(engine.pressUntil != nil || (walk.bluetoothProblem != nil && !walk.practiceOn))
        // Without the seconds, which VoiceOver would read out one after another.
        .accessibilityLabel(engine.pressUntil == nil ? label : engine.pressMatched ? "Matched" : "Pressed")
        .accessibilityIdentifier("press")
    }

    @ViewBuilder private func matches(_ engine: Engine) -> some View {
        if !engine.matches.isEmpty {
            Heading("Last 24 hours", font: .title).padding(.top, 12)
            VStack(spacing: 0) {
                ForEach(engine.matches) { match in
                    Button { walk.found = WalkByModel.Found(match: match) } label: {
                        Line { TwoLines(title: "\(match.colour) \(match.word)", detail: time(match.at)) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func time(_ date: Date) -> String {
        let at = Int(date.timeIntervalSince1970)
        return DayMark(occurredAt: at, utcOffset: app.device.utcOffset(at: at), approached: false, late: false).clock
    }
}

private struct MatchPage: View {
    @Environment(AppModel.self) private var app
    let walk: WalkByModel
    let found: WalkByModel.Found
    let follow: (IOIID, Step) -> Void

    var body: some View {
        Page(centred: true) {
            Heading("You both pressed", font: .title)
            Sign(match: found.match)
            if found.match.isPractice {
                Muted("Practice person. Not a real person, and it does this with everyone.")
            } else {
                Text("Compare it with theirs. A different colour or word means it wasn't you two. The same one isn't proof.")
                Muted("A press isn't aimed, and this doesn't say who they are.", font: .footnote)
            }
            outcome
        } footer: {
            footer
        }
    }

    @ViewBuilder private var outcome: some View {
        switch found.logged {
        case .logged? where app.sync.saveFailed:
            ErrorText(text: "Not saved yet. Free some space on this iPhone.")
        case .logged?: Muted("Logged as an IOI. +1 point")
        case .tooSoon?: Muted("Already logged")
        case .dayFull?: Muted("That's plenty for today")
        case .outOfRange?, .unavailable?: ErrorText(text: "The IOI didn't save.")
        case nil: EmptyView()
        }
    }

    @ViewBuilder private var footer: some View {
        if case .logged(let entry)? = found.logged {
            Button("Did you say hi?") { follow(entry.id, .approached) }.buttonStyle(.app())
            Button("Not yet") { walk.found = nil }.buttonStyle(.app(.secondary))
        } else {
            if found.canLog && found.logged == nil {
                Button("Log it as an IOI") { walk.log() }.buttonStyle(.app())
            }
            Button("Done") { walk.found = nil }.buttonStyle(.app(.secondary))
        }
    }
}

/// The colour is also named, for anyone who can't tell the colours apart.
private struct Sign: View {
    let match: Match

    var body: some View {
        VStack(spacing: 12) {
            Circle().fill(colour).frame(width: 120, height: 120).accessibilityHidden(true)
            Heading("\(match.colour) \(match.word)")
        }
    }

    private var colour: Color {
        let colours: [Color] = [.red, .orange, .yellow, .green, .blue, .purple]  // the order of Match.colours
        return colours[Match.colours.firstIndex(of: match.colour) ?? 0]
    }
}

/// A tick box with its words, like the one at sign-up.
private struct Tick: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.edge, lineWidth: 2)
                    .background(isOn ? Color.ink : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .overlay {
                        if isOn {
                            Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(Color.base)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityValue(isOn ? "Ticked" : "Not ticked")
    }
}
#endif
