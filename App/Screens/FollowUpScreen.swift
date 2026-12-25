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

    init(id: IOIID, start: Step, close: @escaping () -> Void) {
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
                    case .contact: ContactStep(entry: entry, progress: progress(entry, 3)) { afterContact(entry) }
                    case .selfie: SelfieStep(entry: entry, progress: progress(entry, 4)) { step = nil }
                    case nil: DoneStep(entry: entry, close: close)
                    }
                }
                .transition(.push(from: .trailing))
            }
            .motion(step)
            .onChange(of: step) { AccessibilityNotification.ScreenChanged().post() }
            .confirmationDialog("This erases the saved contact.", isPresented: erasingShown, titleVisibility: .visible,
                                presenting: erasing) { erase in
                // The dialog may clear `erasing` before this runs.
                Button("Erase contact", role: .destructive) { erase() }
                Button("Keep it", role: .cancel) {}
            }
        } else {
            Color.base.ignoresSafeArea().onAppear(perform: close)
        }
    }

    private var erasingShown: Binding<Bool> {
        Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } })
    }

    private func unlessContact(_ action: @escaping () -> Void) {
        if model.contact(id) == nil { action() } else { erasing = action }
    }

    private func progress(_ entry: Entry, _ count: Int) -> Progress {
        Progress(entry: entry, count: count, close: close)
    }

    /// The moment being asked about at the top, the question beside its answers.
    @ViewBuilder private func moment(_ entry: Entry, _ count: Int) -> some View {
        // At accessibility sizes the question and answers need the whole screen.
        if textSize.isAccessibilitySize {
            progress(entry, count)
        } else {
            Progress(entry: entry, count: count, close: close, timed: false)
            EntryMoment(entry: entry)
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
            moment(entry, 1)
        } footer: {
            question("Did you approach?", "An approach is worth 3 points, however it goes.")
            Button("Yes, I did") {
                model.answer(id, approached: .yes)
                step = .gotContact
            }
            .buttonStyle(.app(.flare))
            Button("Not this time") {
                unlessContact {
                    model.answer(id, approached: .no)
                    step = .selfie
                }
            }
            .buttonStyle(.app(.secondary))
            Button("Skip") { step = .selfie }.buttonStyle(.app(.secondary))
        }
    }

    private func gotContact(_ entry: Entry) -> some View {
        Page {
            moment(entry, 2)
        } footer: {
            question("Did you get their contact?", "A no is a normal answer. Leave it there.")
            Button("Yes") {
                model.answer(id, gotContact: .yes)
                step = .contact
            }
            .buttonStyle(.app())
            Button("No") {
                unlessContact {
                    model.answer(id, gotContact: .no)
                    step = .selfie
                }
            }
            .buttonStyle(.app(.secondary))
            Button("Skip") { step = .selfie }.buttonStyle(.app(.secondary))
        }
    }

    private func afterContact(_ entry: Entry) {
        // A contact can be edited after the 48 h lock, a selfie can't be added.
        if model.canEdit(entry) { step = .selfie } else { close() }
    }
}

/// The time, a way out, and four bars.
struct Progress: View {
    let entry: Entry
    let count: Int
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
            HStack(spacing: 4) {
                ForEach(1...4, id: \.self) { index in
                    Capsule().fill(index <= count ? Color.ink : Color.edge).frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(count) of 4")
        }
        .padding(.bottom, 20)
    }
}

/// The time of the entry, and where it sits on its day.
private struct EntryMoment: View {
    @Environment(AppModel.self) private var model
    let entry: Entry

    var body: some View {
        let day = model.day(of: entry)
        let name = dayName(day, today: model.today)
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.mark.clock).figure(.number).padding(.leading, -2)
                Muted(name + (entry.source == .phone ? "" : " · from your watch"))
            }
            .accessibilityElement(children: .combine)
            DayLine(marks: model.entries.filter { model.day(of: $0) == day }.map(\.mark), axis: true, label: name)
                .padding(.top, 16)
        }
    }
}

/// The mark lands as a ring; an approach fills it orange and the points count up.
private struct DoneStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: Entry
    let close: () -> Void
    /// 0 before anything has moved, then the points shown.
    @State private var shown = 0

    private var total: Int { points(iois: 1, approaches: entry.approached == .yes ? 1 : 0) }

    var body: some View {
        let count = reduceMotion ? total : shown
        let filled = entry.approached == .yes && count > 1
        let day = model.day(of: entry)
        let marks: [DayMark] = model.entries
            .filter { model.day(of: $0) == day && (count > 0 || $0.id != entry.id) }
            .map {
                $0.id == entry.id && !filled
                    ? DayMark(occurredAt: $0.occurredAt, utcOffset: $0.utcOffset, approached: false, late: isLate($0))
                    : $0.mark
            }
        Page(centred: true) {
            HStack(spacing: 16) {
                DayMarkShape(approached: filled, late: isLate(entry), size: 32)
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text("+\(max(count, 1))").figure(.number)
                        .contentTransition(.numericText(value: Double(count)))
                    Text(total == 1 ? "point" : "points").font(.title)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(counted(total, "point"))
            Heading("On your line", font: .title)
            Muted(entry.approached == .yes ? "1 IOI, 1 approach." : "1 IOI.")
            if model.sync.saveFailed {
                Notice(title: "Couldn't save", detail: "Free some space on this iPhone, then open the app again.")
            }
            DayLine(marks: marks, axis: true, label: dayName(day, today: model.today))
                .padding(.vertical, 16)
        } footer: {
            Button("Done", action: close).buttonStyle(.app())
        }
        .task {
            guard !reduceMotion else { return }
            var wait = 0.2
            for value in 1...total {
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
                withAnimation(.quick) { shown = value }
                wait = 0.07
            }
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
                    .accessibilityLabel(kind == .instagram ? "Instagram handle" : "Phone number")
                    .accessibilityIdentifier("contactField")
            }
            .field(failed: error != nil)
            .contentShape(Rectangle())
            .onTapGesture { typing = true }
            ErrorText(text: error)
            Notice(title: "Stays on this iPhone",
                   detail: "Never uploaded. Not in your recap, feed or the leaderboard. Delete it any time.")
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
    }

    private func save() {
        typing = false
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            // Clearing the field of a saved contact removes it.
            model.setContact(entry.id, kind, "")
            return next()
        }
        switch model.setContact(entry.id, kind, text) {
        case .saved: next()
        case .invalid:
            error = kind == .instagram ? "That isn't an Instagram handle. Use letters, numbers, dots or underscores." : "That isn't a phone number. Enter 7 to 15 digits, with + for a country code."
        case .unavailable: error = "Couldn't save it. Try again."
        }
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
        .onDisappear { camera.stop() }
    }

    private var on: some View {
        Page {
            progress
            Heading("Selfie for the recap?")
            Muted("Just you in the frame. It stays on this iPhone; friends never get it.")
            CameraPreview(session: camera.session)
                .aspectRatio(6 / 7, contentMode: .fit)
                .background(Color.surface)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityElement()
                .accessibilityLabel("Front camera preview")
            ErrorText(text: failed ? "That selfie didn't save. Try again." : nil)
        } footer: {
            Button("Take selfie") {
                busy = true
                Task {
                    let photo = await camera.capture()
                    busy = false
                    if let photo, model.setSelfie(entry.id, jpeg: photo) { next() } else { failed = true }
                }
            }
            .buttonStyle(.app())
            .disabled(state != .ready || busy)
            Button("Skip", action: next).buttonStyle(.app(.secondary))
        }
    }

    private var off: some View {
        Page {
            progress
            Heading(state == .denied ? "Camera is off" : "Camera isn't available")
            Muted(state == .denied
                  ? "Allow camera access in Settings to add a selfie. Your IOI is saved either way."
                  : "The front camera isn't available. Your IOI is saved either way.")
        } footer: {
            if state == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.app(.secondary))
            }
            Button("Finish without one", action: next).buttonStyle(.app())
        }
    }
}
