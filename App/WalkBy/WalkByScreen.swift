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
    }
}

private struct PressPage: View {
    @Environment(AppModel.self) private var app
    let walk: WalkByModel
    let close: () -> Void
    @State private var ticked = false

    var body: some View {
        // Reading the engine redraws this on every tick, which keeps the countdown current.
        let engine = walk.engine
        Page {
            Button("Close", action: close).buttonStyle(.app(.quiet, compact: true))
            Heading("Walk-by")
            if !walk.isAdult {
                intro
            } else if engine.isOn {
                on(engine)
            } else {
                Muted("Off. Your iPhone isn't looking for anyone.")
                intro
            }
            ErrorText(text: walk.notice)
            if walk.isAdult {
                Tick(title: "Practice person", isOn: Bindable(walk).practiceOn)
                    .accessibilityIdentifier("practice")
                    .padding(.top, 12)
                Muted("For trying walk-by with one iPhone. Not a real person.", font: .footnote)
                matches(engine)
            }
        } footer: {
            if !walk.isAdult {
                Tick(title: "I am 18 or older", isOn: $ticked).accessibilityIdentifier("adult")
                Button("Continue") { walk.confirmAdult() }.buttonStyle(.app()).disabled(!ticked)
            } else if engine.isOn {
                press(engine)
                Button("Switch off") { walk.send(.setOn(false)) }.buttonStyle(.app(.secondary))
            } else {
                Button("Switch on") { walk.send(.setOn(true)) }.buttonStyle(.app())
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Two people walk past each other and each presses \"I like them\". If both did, both iPhones show it. If only one did, the other iPhone shows nothing.")
                .padding(.bottom, 12)
            Line { TwoLines(title: "A match sees", detail: "Your display name, only if you both pressed") }
            Line { TwoLines(title: "Keep this screen open", detail: "Both of you. A locked iPhone matches no one.") }
            Line { TwoLines(title: "A press isn't aimed", detail: "If someone else near you presses too, you could match them. A changed copy of the app could find out that you pressed.") }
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
        .accessibilityIdentifier("press")
    }

    @ViewBuilder private func matches(_ engine: Engine) -> some View {
        if !engine.matches.isEmpty {
            Heading("Last 24 hours", font: .title).padding(.top, 12)
            VStack(spacing: 0) {
                ForEach(engine.matches) { match in
                    Button { walk.found = WalkByModel.Found(match: match, logged: nil) } label: {
                        Line { TwoLines(title: match.firstName, detail: time(match.at)) }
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
    let walk: WalkByModel
    let found: WalkByModel.Found
    let follow: (IOIID, Step) -> Void
    @State private var blocking = false

    var body: some View {
        let match = found.match
        let practice = match.id == Practice.identity
        Page(centred: true) {
            Heading("You both pressed", font: .title)
            Heading(match.firstName)
            if practice {
                Muted("Not a real person. It does this with everyone.")
            } else {
                Text("Now one of you has to say something.")
                Muted("Check it's who you meant. A press isn't aimed.", font: .footnote)
            }
            switch found.logged {
            case .logged?: Muted("Logged as an IOI. +1 point")
            case .tooSoon?: Muted("Already logged")
            case .dayFull?: Muted("That's plenty for today")
            case .outOfRange?, .unavailable?: ErrorText(text: "The IOI didn't save.")
            case nil: EmptyView()
            }
        } footer: {
            if case .logged(let entry)? = found.logged {
                Button("Did you say hi?") { follow(entry.id, .approached) }.buttonStyle(.app())
                Button("Not yet") { walk.found = nil }.buttonStyle(.app(.secondary))
            } else {
                Button("Done") { walk.found = nil }.buttonStyle(.app())
            }
            if !practice {
                Button("Block \(match.firstName)") { blocking = true }.buttonStyle(.app(.quiet))
                    .confirmationDialog("Block \(match.firstName)?", isPresented: $blocking, titleVisibility: .visible) {
                        Button("Block", role: .destructive) { walk.send(.block(match.id)) }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("You won't match again, unless either of you starts over. They aren't told.")
                    }
            }
        }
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
