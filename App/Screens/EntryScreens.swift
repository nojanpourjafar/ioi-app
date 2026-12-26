import Accessibility
import IOICore
import IOIPrivate
import IOIWire
import SwiftUI
import UIKit

/// Everything that covers the tabs.
enum Route: Identifiable {
    /// `at` is the picked time of a backdated add, kept for a retry.
    case log(LogResult, at: Int? = nil)
    case backdate
    /// A nil step is the done screen.
    case followUp(IOIID, Step?)
    case detail(IOIID)
    case recap(Int)
    #if WALK_BY
    case walkBy
    #endif

    var id: String {
        switch self {
        // Its own id, so "Try again" that works arrives like a new screen.
        case .log(.logged, _): "logged"
        case .log: "log"
        case .backdate: "backdate"
        case .followUp(let id, _): "followUp\(id.raw)"
        case .detail(let id): "detail\(id.raw)"
        case .recap(let day): "recap\(day)"
        #if WALK_BY
        case .walkBy: "walkBy"
        #endif
        }
    }
}

/// One cover that moves between screens without being dismissed and shown again.
struct RouteScreen: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State var route: Route
    @State private var backdated = 0

    init(route: Route, close: @escaping () -> Void) {
        self.close = close
        _route = State(initialValue: route)
    }

    var body: some View {
        // Each next screen comes in from the right.
        ZStack {
            screen.transition(.push(from: .trailing))
        }
        .background(Color.base.ignoresSafeArea())
        .motion(route.id)
        // A full-screen cover has no VoiceOver close gesture of its own.
        .accessibilityAction(.escape, close)
        .sensoryFeedback(.impact(weight: .medium), trigger: backdated)
        // VoiceOver and Switch Control start again at the top of the new screen.
        .onChange(of: route.id) { AccessibilityNotification.ScreenChanged().post() }
    }

    @ViewBuilder private var screen: some View {
        switch route {
        case .log(.logged(let entry), nil):
            LoggedScreen(id: entry.id, close: close) { route = .followUp(entry.id, $0) }
        case .log(let result, let at):
            LogRefusedScreen(result: result, at: at, close: close) { show($0, at: at) }
        case .backdate:
            BackdateScreen(close: close) { show($0, at: $1) }
        case .followUp(let id, let step):
            FollowUpScreen(id: id, start: step, close: close)
        case .detail(let id):
            DetailScreen(id: id, close: close) { route = .followUp(id, $0) }
        case .recap(let day):
            RecapCover(day: day, close: close)
        #if WALK_BY
        case .walkBy:
            WalkByScreen(close: close) { route = .followUp($0, $1) }
        #endif
        }
    }

    private func show(_ result: LogResult, at: Int?) {
        // A second tap as the screen leaves would cover what the first one opened with "Already logged".
        switch route {
        case .backdate, .log(.unavailable, _): break
        default: return
        }
        // "Just now" and undo are only for a live log.
        if at != nil, case .logged(let entry) = result {
            if !model.sync.saveFailed { backdated += 1 }
            route = .followUp(entry.id, .approached)
        } else {
            route = .log(result, at: at)
        }
    }
}

private struct LoggedScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    let id: IOIID
    let close: () -> Void
    let follow: (Step?) -> Void
    @State private var undoLeft = 10
    /// The time settles and the new mark drops onto the line, with the haptic.
    @State private var landed = false
    /// Too short for the day line and all three answers.
    @State private var short = false
    /// Left open past the entry's 48 hours.
    @State private var locked = false

    var body: some View {
        if let entry = model.entries.first(where: { $0.id == id }) {
            // A failed save is shown as it is, with nothing to celebrate.
            let still = reduceMotion || model.sync.saveFailed
            // Ten seconds is too short for VoiceOver or Switch Control: Undo stays until the screen goes.
            let timed = !voiceOver && !switchControl
            // At accessibility sizes, and on small phones, the answers need the room.
            let tight = textSize.isAccessibilitySize || short
            Page {
                HStack {
                    if undoLeft > 0 {
                        // The seconds would break the button in two at accessibility sizes; VoiceOver still has them.
                        Button(timed && !textSize.isAccessibilitySize ? "Undo · \(undoLeft) s" : "Undo") {
                            model.delete(id)
                            if !model.sync.saveFailed { announceResult("Undone") }
                            close()
                        }
                        .buttonStyle(.app(.secondary, compact: true))
                        .accessibilityLabel("Undo")
                        .accessibilityValue(timed ? counted(undoLeft, "second") + " left" : "")
                    }
                    Spacer()
                    // Where the next steps have it, so it stays put as they come in.
                    Button("Close", action: close).buttonStyle(.app(.quiet, compact: true))
                }
                // Undo fades when its time is up.
                .motion(undoLeft > 0)
                // Proportional digits: this time never changes, so nothing needs to line up.
                // Huge already, so large text takes the smaller face and leaves the answers nearer.
                Text(entry.mark.clock).font(textSize.isAccessibilitySize ? .number : .hero)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .scaleEffect(landed || still ? 1 : 1.12, anchor: .leading)
                    .padding(.leading, -4)
                    .padding(.top, tight ? 0 : 32)
                    .padding(.bottom, -24)
                Heading(model.sync.saveFailed ? "Not saved yet" : "IOI logged, just now", font: .title)
                if !model.sync.saveFailed { Muted("+1 point") }
                if model.sync.saveFailed {
                    Notice(title: "Couldn't save", detail: "Free some space on this iPhone, then open the app again.")
                }
                if !tight {
                    // The entry's own day: at 04:00 today starts again without it.
                    let day = model.day(of: entry)
                    DayLine(marks: model.entries.filter { model.day(of: $0) == day && (landed || still || $0.id != id) }.map(\.mark),
                            axis: true, label: dayName(day, today: model.today))
                        .padding(.vertical, 12)
                }
            } footer: {
                // The question and its answers are read before everything above them.
                Heading("Did you approach?")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilitySortPriority(1)
                Button("Yes, I did") {
                    if model.answer(id, approached: .yes) { follow(.gotContact) } else { locked = true }
                }
                .buttonStyle(.app(.flare))
                .accessibilitySortPriority(1)
                Button("Not this time") {
                    if model.answer(id, approached: .no) { follow(nil) } else { locked = true }
                }
                .buttonStyle(.app(.secondary))
                .accessibilitySortPriority(1)
                Button("Skip", action: close).buttonStyle(.app(.secondary))
                    .accessibilitySortPriority(1)
            }
            .lockedAlert($locked, close: close)
            .onGeometryChange(for: Bool.self) { $0.size.height < 760 } action: { short = $0 }
            .task(id: timed) {
                while timed && undoLeft > 0 {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    undoLeft -= 1
                }
            }
            .task {
                // Once the cover is up.
                do { try await Task.sleep(for: .seconds(0.25)) } catch { return }
                withAnimation(reduceMotion ? nil : .quick) { landed = true }
                // The question is read first, which would leave this until after every button.
                if model.sync.saveFailed {
                    AccessibilityNotification.Announcement("Not saved yet. Free some space on this iPhone.").post()
                }
            }
            .sensoryFeedback(trigger: landed) { [failed = model.sync.saveFailed] _, _ in
                failed ? .error : .impact(weight: .medium)
            }
        } else {
            Color.base.ignoresSafeArea().onAppear(perform: close)
        }
    }
}

private struct LogRefusedScreen: View {
    @Environment(AppModel.self) private var model
    let result: LogResult
    let at: Int?
    let close: () -> Void
    let retried: (LogResult) -> Void
    @State private var shown = false

    var body: some View {
        Page(centred: true) {
            Heading(words.title)
            Muted(words.detail)
        } footer: {
            if result == .unavailable {
                Button("Try again") {
                    let again = model.log(at: at)
                    // The same screen again changes nothing that can be heard.
                    if again == .unavailable { AccessibilityNotification.Announcement("Still couldn't save it.").post() }
                    retried(again)
                }
                .buttonStyle(.app())
                Button("Discard", action: close).buttonStyle(.app(.quiet))
            } else {
                Button("OK", action: close).buttonStyle(.app(.secondary))
            }
        }
        // Log was pressed for the usual thump; say by touch that nothing was added.
        .onAppear { shown = true }
        .sensoryFeedback(result == .unavailable ? .error : .warning, trigger: shown)
    }

    private var words: (title: String, detail: String) { result.refusal(backdated: at != nil) }
}

extension LogResult {
    /// What the refused screen says. `backdated` is an entry added for an earlier time.
    func refusal(backdated: Bool) -> (title: String, detail: String) {
        switch self {
        case .tooSoon:
            ("Already logged", backdated ? "You already have one within 30 seconds of that time."
                : "You logged one less than 30 seconds ago.")
        case .dayFull:
            (backdated ? "That day is full" : "That's plenty for today", "10 entries is the most a day holds.")
        // A retry can come after the picked time has passed the 48 hours.
        case .outOfRange: ("Too long ago", "Entries can be added up to 48 hours back.")
        default: ("That one didn't save", "This iPhone couldn't save it. Free up some space or unlock it, then try again.")
        }
    }
}

private struct BackdateScreen: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    let added: (LogResult, Int) -> Void
    @State private var time = Date.distantPast
    @State private var error: String?

    var body: some View {
        let now = model.device.now()
        let picked = Int(time.timeIntervalSince1970)
        let offset = model.device.utcOffset(at: picked)
        let day = dayNumber(at: picked, utcOffset: offset)
        Page {
            Heading("Add an earlier one")
            Muted("Up to 48 hours back. It's marked \"added late\" and still scores.")
            DatePicker("Time", selection: $time, in: date(now - editWindow + 60)...date(now))
                // Day before month and a 24-hour clock, like the rest of the app.
                .environment(\.locale, Locale(identifier: "en_GB"))
                .tint(.ink)
                .frame(minHeight: 56)
                .padding(.top, 12)
            ErrorText(text: error)
            DayLine(marks: model.entries.filter { model.day(of: $0) == day }.map(\.mark)
                        + [DayMark(occurredAt: picked, utcOffset: offset, approached: false, late: true)],
                    axis: true, label: dayName(day, today: model.today))
            Muted("You can't edit the time later. To change it, delete the entry and add it again.", font: .footnote)
        } footer: {
            Button("Add IOI") {
                let result = model.log(at: picked)
                if result == .outOfRange {
                    error = "Pick a time in the last 48 hours."
                } else {
                    added(result, picked)
                }
            }
            .buttonStyle(.app())
            Button("Cancel", action: close).buttonStyle(.app(.quiet))
        }
        .onAppear { if time == .distantPast { time = date(now - 3600) } }
        .onChange(of: time) { error = nil }
    }

    private func date(_ seconds: Int) -> Date { Date(timeIntervalSince1970: Double(seconds)) }
}

private struct DetailScreen: View {
    @Environment(AppModel.self) private var model
    let id: IOIID
    let close: () -> Void
    let follow: (Step) -> Void
    @State private var deleting = false
    @State private var removingSelfie = false
    @State private var selfieError: String?

    var body: some View {
        if let entry = model.entries.first(where: { $0.id == id }) {
            let editable = model.canEdit(entry)
            let contact = model.contact(id)
            Page {
                // The same chevron as the screens pushed from You, held to the margin.
                Button(action: close) {
                    Image(systemName: "chevron.left").fontWeight(.semibold).frame(minWidth: 44, alignment: .leading)
                }
                .buttonStyle(.app(.quiet, compact: true))
                .accessibilityLabel("Back")
                Text(entry.mark.clock).font(.number).lineLimit(1).minimumScaleFactor(0.5)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.leading, -2)
                Muted("\(dayName(model.day(of: entry), today: model.today)) · \(isLate(entry) ? "added late" : "logged at the time")")
                    .padding(.bottom, 16)
                let day = model.day(of: entry)
                DayLine(marks: model.entries.filter { model.day(of: $0) == day }.map(\.mark), axis: true,
                        label: dayName(day, today: model.today), highlight: entry.mark.time)
                    .padding(.bottom, 16)
                row("Approached", word(entry.approached), entry.approached == .unanswered ? "Answer" : "Change",
                    editable ? { follow(.approached) } : nil)
                if entry.approached == .yes {
                    let kind = contact.map { "\($0.kind == .instagram ? "Instagram" : "Number"), stays on this iPhone" }
                    row("Contact", kind ?? (entry.gotContact == .no ? "No" : "None saved"), contact == nil ? "Add" : "Edit",
                        entry.gotContact == .yes ? { follow(.contact) } : editable ? { follow(.gotContact) } : nil)
                }
                // The recap only shows one on an approach.
                if entry.approached == .yes || entry.selfieFile != nil {
                    row("Selfie", entry.selfieFile == nil ? "None" : "Stays on this iPhone",
                        entry.selfieFile == nil ? "Add" : "Retake", editable ? { follow(.selfie) } : nil)
                }
                // Here for someone who closed the logged screen and hasn't gone over yet.
                ExpectedScale(entry: entry).padding(.top, 12)
                SelfieImage(url: model.selfieURL(entry))
                // Past the 48 hours too: taking a picture away is always allowed.
                if entry.selfieFile != nil {
                    Button("Remove selfie") { removingSelfie = true }.buttonStyle(.app(.quiet, compact: true))
                        .confirmationDialog("Remove this selfie?", isPresented: $removingSelfie,
                                            titleVisibility: .visible) {
                            Button("Remove", role: .destructive) {
                                let removed = model.deleteSelfie(id)
                                selfieError = removed ? nil
                                    : "Couldn't remove it. Free some space on this iPhone, then try again."
                                if removed { announceResult("Selfie removed") }
                            }
                            Button("Keep it", role: .cancel) {}
                        } message: {
                            Text("The entry stays, and so does your score.")
                        }
                }
                ErrorText(text: selfieError)
            } footer: {
                Button("Delete entry") { deleting = true }.buttonStyle(.app(.secondary))
                    .confirmationDialog("Delete this entry?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            close()
                            model.delete(id)
                            if !model.sync.saveFailed { announceResult("Deleted") }
                        }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("Its contact and selfie go too, and your score updates.")
                    }
            }
        } else {
            Color.base.ignoresSafeArea().onAppear(perform: close)
        }
    }

    private func word(_ answer: Answer) -> String {
        switch answer {
        case .yes: "Yes"
        case .no: "No"
        case .unanswered: "Not answered"
        }
    }

    private func row(_ title: String, _ detail: String, _ verb: String, _ action: (() -> Void)?) -> some View {
        Line {
            TwoLines(title: title, detail: detail)
            if let action {
                // "Add" and "Change" end on the same edge.
                Button(action: action) { Text(verb).frame(minWidth: 44, alignment: .trailing) }
                    .buttonStyle(.app(.quiet, compact: true))
                    .accessibilityLabel(title == "Approached" ? verb == "Answer" ? "Answer approach question" : "Change approach answer" : "\(verb) \(title.lowercased())")
            }
        }
    }
}

struct SelfieImage: View {
    let url: URL?
    var width: CGFloat = 120

    var body: some View {
        if let url, let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: width * 1.25)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityLabel("Your selfie")
        }
    }
}
