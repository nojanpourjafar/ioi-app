import Accessibility
import IOICore
import IOIPrivate
import IOIWire
import SwiftUI
import UIKit

/// One question per screen. Skip writes nothing, so reopening an entry can't erase an answer by skipping.
struct FollowUpScreen: View {
    @Environment(AppModel.self) var model
    @Environment(\.dynamicTypeSize) var textSize
    let id: IOIID
    let close: () -> Void
    @State var step: Step?
    @State var erasing: (() -> Void)?
    /// Too short for the time, the line, the question and three answers.
    @State var short = false
    /// An answer came after the entry's 48 hours.
    @State var locked = false
    /// A step is coming in: a double tap must not answer the next question too.
    @State var arriving = false

    init(id: IOIID, start: Step?, close: @escaping () -> Void) {
        self.id = id
        self.close = close
        _step = State(initialValue: start)
    }

    var body: some View {
        if let entry = model.entries.first(where: { $0.id == id }) {
            // Steps only go forward, so they always come in from the right.
            ZStack {
                Group {
                    switch step {
                    case .approached: approached(entry)
                    case .gotContact: gotContact(entry)
                    case .contact:
                        ContactStep(entry: entry, progress: progress(entry, 3, of: model.canEdit(entry) ? 4 : 3)) {
                            afterContact(entry)
                        }
                    case .selfie: SelfieStep(entry: entry, progress: selfieProgress(entry)) {
                            move(to: nil, if: model.canEdit(entry))
                        }
                    case nil: DoneStep(entry: entry, close: close)
                    }
                }
                .transition(.push(from: .trailing))
            }
            .motion(step)
            .allowsHitTesting(!arriving)
            // Also on the way in from "Yes, I did" on the logged screen.
            .task(id: step) {
                arriving = true
                do { try await Task.sleep(for: .seconds(0.25)) } catch { return }
                arriving = false
            }
            .onGeometryChange(for: Bool.self) { $0.size.height < 715 } action: { short = $0 }
            .onChange(of: step) { AccessibilityNotification.ScreenChanged().post() }
            .lockedAlert($locked, close: close)
        } else {
            Color.base.ignoresSafeArea().onAppear(perform: close)
        }
    }

    private var erasingShown: Binding<Bool> {
        Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } })
    }

    /// On the button that erases, so the question points at it. Only one of the two is on screen.
    private func asksToErase(_ button: some View) -> some View {
        button.confirmationDialog("This erases the saved contact.", isPresented: erasingShown, titleVisibility: .visible,
                                  presenting: erasing) { erase in
            // The dialog may clear `erasing` before this runs.
            Button("Erase contact", role: .destructive) { erase() }
            Button("Keep it", role: .cancel) {}
        }
    }

    private func unlessContact(_ action: @escaping () -> Void) {
        if model.contact(id) == nil { action() } else { erasing = action }
    }

    private func move(to next: Step?, if open: Bool) {
        if open { step = next } else { locked = true }
    }

    private func progress(_ entry: Entry, _ count: Int, of total: Int) -> Progress {
        Progress(entry: entry, count: count, total: total, close: close)
    }

    /// The contact step was only part of it after a yes to their contact.
    private func selfieProgress(_ entry: Entry) -> Progress {
        let total = entry.approached != .yes ? 1 : entry.gotContact == .yes ? 4 : 3
        return progress(entry, total, of: total)
    }

    /// The moment being asked about at the top, the question beside its answers.
    @ViewBuilder private func moment(_ entry: Entry, _ count: Int, of total: Int) -> some View {
        // At accessibility sizes the question and answers need the room, and so does a rating on a small phone.
        if textSize.isAccessibilitySize || (short && count == 2 && model.awkwardness(entry.id) != nil && model.canEdit(entry)) {
            progress(entry, count, of: total)
        } else {
            Progress(entry: entry, count: count, total: total, close: close, timed: false)
            // A small phone has room for the time but not the line.
            EntryMoment(entry: entry, line: !short)
        }
    }

    private func question(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title)
            Muted(detail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 12)
    }

    private func approached(_ entry: Entry) -> some View {
        Page {
            // Only this step is certain: "Not this time" ends it.
            moment(entry, 1, of: 1)
        } footer: {
            question("Did you approach?", "Either answer is fine. A no from them ends it.")
            Button("Yes, I did") {
                move(to: .gotContact, if: model.answer(id, approached: .yes))
            }
            .buttonStyle(.app(.flare))
            asksToErase(Button("Not this time") {
                unlessContact {
                    move(to: nil, if: model.answer(id, approached: .no))
                }
            }
            .buttonStyle(.app(.secondary)))
            // Not answering now ends it. Finish on Today brings the question back.
            Button("Skip") { move(to: nil, if: model.canEdit(entry)) }.buttonStyle(.app(.secondary))
        }
    }

    private func gotContact(_ entry: Entry) -> some View {
        Page {
            // The contact step joins the count on a yes.
            moment(entry, 2, of: 3)
        } footer: {
            // Only beside a guess, and on this screen so that it adds no step.
            if let answer = model.awkwardness(entry.id), model.canEdit(entry) {
                AwkwardScale(question: "How awkward was it?", detail: "Optional. 1 not at all, 5 very.",
                             value: answer.was, name: "was") {
                    // A full phone refuses a rating too, which is not the lock.
                    if !model.rate(entry.id, was: $0) && !model.canEdit(entry) { locked = true }
                }
                    .padding(.bottom, 12)
            }
            question("Did you get their contact?", "A no is a normal answer. Leave it there.")
            Button("Yes") {
                move(to: .contact, if: model.answer(id, gotContact: .yes))
            }
            .buttonStyle(.app())
            asksToErase(Button("No") {
                unlessContact {
                    move(to: .selfie, if: model.answer(id, gotContact: .no))
                }
            }
            .buttonStyle(.app(.secondary)))
            Button("Skip") { move(to: .selfie, if: model.canEdit(entry)) }.buttonStyle(.app(.secondary))
        }
    }

    private func afterContact(_ entry: Entry) {
        // A contact can be edited after the 48 h lock, a selfie can't be added.
        if model.canEdit(entry) { step = .selfie } else { close() }
    }
}

extension View {
    /// Says why an answer was not taken, then leaves.
    func lockedAlert(_ locked: Binding<Bool>, close: @escaping () -> Void) -> some View {
        alert("Answers lock after 48 hours.", isPresented: locked) { Button("OK", action: close) }
    }
}

/// The time, a way out, and a bar for each step that is certain to come.
struct Progress: View {
    let entry: Entry
    let count: Int
    let total: Int
    let close: () -> Void
    /// False where the screen already shows the time large.
    var timed = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if timed {
                    Muted(entry.mark.clock + (entry.source == .phone ? "" : " · from your watch"), font: .footnote)
                }
                Spacer()
                Button("Close", action: close).buttonStyle(.app(.quiet, compact: true))
            }
            // A lone step needs no bar.
            if total > 1 {
                HStack(spacing: 4) {
                    ForEach(1...total, id: \.self) { index in
                        Capsule().fill(index <= count ? Color.ink : Color.edge).frame(height: 4)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(count) of \(total)")
            }
        }
        .padding(.bottom, 20)
    }
}

/// The time of the entry, and where it sits on its day.
private struct EntryMoment: View {
    @Environment(AppModel.self) private var model
    let entry: Entry
    var line = true

    var body: some View {
        let day = model.day(of: entry)
        let name = dayName(day, today: model.today)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.mark.clock).figure(.number, tabular: false).padding(.leading, -2)
                Muted(name + (entry.source == .phone ? "" : " · from your watch"))
            }
            .accessibilityElement(children: .combine)
            if line {
                DayLine(marks: model.entries.filter { model.day(of: $0) == day }.map(\.mark), axis: true, label: name)
                    .padding(.top, 16)
            }
        }
    }
}

/// The mark drops onto the day as a ring; an approach fills it orange while the points count up.
private struct DoneStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    let entry: Entry
    let close: () -> Void
    @State private var landed = false
    @State private var shown = 1
    /// What came of asking for tonight's note.
    @State private var told: Bool?

    private var total: Int { points(iois: 1, approaches: entry.approached == .yes ? 1 : 0) }

    var body: some View {
        // A failed save is shown as it is, with nothing to celebrate.
        let still = reduceMotion || model.sync.saveFailed
        let count = still ? total : shown
        let day = model.day(of: entry)
        Page(centred: true) {
            VStack(alignment: .leading, spacing: 0) {
                // Huge already, so large text takes the smaller face.
                Text(entry.mark.clock).figure(textSize.isAccessibilitySize ? .number : .hero, tabular: false)
                if entry.approached == .yes { Heading("Said hello") }
            }
            .accessibilityElement(children: .combine)
            score(count)
            DayLine(marks: marks(day, filled: entry.approached == .yes && count > 1, landed: landed || still),
                    axis: true, label: dayName(day, today: model.today), highlight: entry.mark.time)
                .padding(.vertical, 24)
            Heading("It's on your day", font: .title)
            // Where the recap is, at the moment there is first something to play.
            if day == model.today && !model.sync.saveFailed {
                Muted("Tap Play your day on Today to watch it back.", font: .footnote)
            }
            // Past 20:30 nothing is set for tonight.
            if told == true && model.eveningNote && model.canHearTonight && !model.sync.saveFailed {
                Muted("We'll tell you at 20:30. Turn it off under You.", font: .footnote)
            }
            ErrorText(text: told == false ? "Notifications are off in Settings." : nil)
            if model.sync.saveFailed {
                Notice(title: "Couldn't save", detail: "Free some space on this iPhone, then open the app again.")
            }
        } footer: {
            Button("Done", action: close).buttonStyle(.app())
            if day == model.today && !model.sync.saveFailed && !model.eveningNote && model.canHearTonight {
                Button("Tell me tonight when it's ready") {
                    let before = told
                    Task {
                        told = await model.setEveningNote(true)
                        if told == true && model.canHearTonight {
                            // A full phone keeps nothing: the notice above says so instead.
                            AccessibilityNotification.Announcement(model.sync.saveFailed
                                ? "Couldn't save. Free some space on this iPhone, then open the app again."
                                : "We'll tell you at 20:30. Turn it off under You.").post()
                        } else if before == false {
                            AccessibilityNotification.Announcement("Notifications are off in Settings.").post()
                        }
                    }
                }
                .buttonStyle(.app(.secondary))
            }
        }
        .task { await land() }
        // The same weights as a mark landing in the recap.
        .sensoryFeedback(trigger: landed) { [failed = model.sync.saveFailed, approached = entry.approached == .yes] _, _ in
            failed ? nil : .impact(weight: approached ? .medium : .light)
        }
    }

    private func score(_ count: Int) -> some View {
        Text("+\(count) \(count == 1 ? "point" : "points")")
            .font(.title)
            .monospacedDigit()
            .foregroundStyle(entry.approached == .yes ? Color.flare : Color.ink)
            .contentTransition(.numericText(value: Double(count)))
            // The total, not the figure on screen, which may still be climbing.
            .accessibilityLabel(counted(total, "point"))
    }

    /// The day's marks: this one is absent until it lands, and a ring until the points pass 1.
    private func marks(_ day: Int, filled: Bool, landed: Bool) -> [DayMark] {
        model.entries
            .filter { model.day(of: $0) == day && (landed || $0.id != entry.id) }
            .map {
                $0.id == entry.id && !filled
                    ? DayMark(occurredAt: $0.occurredAt, utcOffset: $0.utcOffset, approached: false, late: isLate($0))
                    : $0.mark
            }
    }

    /// Once the screen is in: the mark drops, then the points climb to the total.
    private func land() async {
        do { try await Task.sleep(for: .seconds(0.3)) } catch { return }
        withAnimation(reduceMotion ? nil : .quick) { landed = true }
        guard !reduceMotion && total > 1 else { return }
        for value in 2...total {
            do { try await Task.sleep(for: .seconds(value == 2 ? 0.3 : 0.08)) } catch { return }
            withAnimation(.quick) { shown = value }
        }
    }
}

private struct ContactStep: View {
    @Environment(AppModel.self) private var model
    let entry: Entry
    let progress: Progress
    let next: () -> Void
    @State private var kind = Contact.Kind.instagram
    @State private var text = ""
    @State private var error: String?
    @FocusState private var typing: Bool

    var body: some View {
        Page {
            progress
            Heading("Save it for yourself")
            Segments(options: [(.instagram, "Instagram"), (.number, "Number")], selection: $kind)
            HStack(spacing: 8) {
                if kind == .instagram { Muted("@").accessibilityHidden(true) }
                TextField(kind == .instagram ? "their handle" : "their number", text: $text)
                    .keyboardType(kind == .instagram ? .asciiCapable : .phonePad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .submitLabel(.done)
                    // Done on an empty field only puts the keyboard away.
                    .onSubmit { if !text.isEmpty { save() } }
                    .accessibilityLabel(kind == .instagram ? "Instagram handle" : "Phone number")
                    .accessibilityIdentifier("contactField")
                    // Voice Control needs the words in the empty field too.
                    .accessibilityInputLabels((kind == .instagram ? ["Instagram handle", "their handle"]
                                               : ["Phone number", "their number"]) as [String])
            }
            .field(failed: error != nil)
            .contentShape(Rectangle())
            .onTapGesture { typing = true }
            ErrorText(text: error)
            // Out of the way of the keyboard, which would otherwise cover Save.
            if !typing {
                Notice(title: "Stays on this iPhone",
                       detail: "Never uploaded, and never in your recap, Friends or the Board. Delete it any time.")
            }
        } footer: {
            Button("Save on this iPhone", action: save).buttonStyle(.app())
            Button("Skip", action: next).buttonStyle(.app(.secondary))
        }
        .onAppear {
            if let contact = model.contact(entry.id) {
                kind = contact.kind
                text = contact.value
            }
        }
        .onChange(of: kind) { error = nil }
        .onChange(of: text) { error = nil }
    }

    private func save() {
        typing = false
        let before = error
        // Clearing the field of a saved contact removes it, and that can fail too.
        switch model.setContact(entry.id, kind, text) {
        case .saved: next()
        case .invalid:
            error = kind == .instagram ? "That isn't an Instagram handle. Use letters, numbers, dots or underscores." : "That isn't a phone number. Enter 7 to 15 digits, with + for a country code."
        case .unavailable: error = "Couldn't save it. Try again."
        }
        if let error { sayAgain(error, if: before) }
    }
}

private struct SelfieStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let entry: Entry
    let progress: Progress
    let next: () -> Void
    @State private var camera = SelfieCamera()
    @State private var state = SelfieCamera.State.starting
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        Group {
            if state == .denied || state == .unavailable {
                off
            } else {
                on
            }
        }
        .task { state = await camera.start() }
        // A refused camera swaps the whole page.
        .onChange(of: state) {
            if state == .denied || state == .unavailable { AccessibilityNotification.ScreenChanged().post() }
        }
        .onDisappear { camera.stop() }
    }

    private var on: some View {
        Page {
            progress
            Heading("Selfie for the recap?")
            Muted("Just you in the frame. It stays on this iPhone. Friends never get it.")
            CameraPreview(session: camera.session)
                .aspectRatio(6 / 7, contentMode: .fit)
                .background(Color.surface)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityElement()
                .accessibilityLabel("Front camera preview")
                // A share of the screen, so both buttons stay on a small phone.
                .containerRelativeFrame(.vertical) { height, _ in height * 0.38 }
                .frame(maxWidth: .infinity)
            ErrorText(text: failed ? "That selfie didn't save. Try again." : nil)
        } footer: {
            Button("Take selfie") {
                busy = true
                // So that a second failure is shown and spoken again.
                failed = false
                Task {
                    let photo = await camera.capture()
                    busy = false
                    // Past the lock, `next` says so: trying again could never work.
                    let saved = photo.map { model.setSelfie(entry.id, jpeg: $0) } ?? false
                    if saved || !model.canEdit(entry) { next() } else { failed = true }
                }
            }
            .buttonStyle(.app())
            .disabled(state != .ready || busy)
            // Skipping now would still keep the photo being taken.
            Button("Skip", action: next).buttonStyle(.app(.secondary))
                .disabled(busy)
        }
    }

    private var off: some View {
        Page {
            progress
            Heading(state == .denied ? "Camera is off" : "Camera isn't available")
            Muted(state == .denied
                  ? "Allow camera access in Settings to add a selfie. Your entry is saved either way."
                  : "Your entry is saved either way.")
        } footer: {
            Button("Finish without one", action: next).buttonStyle(.app())
            if state == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.app(.secondary))
            }
        }
    }
}
