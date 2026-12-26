import Accessibility
import Foundation
import IOICore
import IOIWire
import Observation
import WatchKit

enum Screen: Equatable {
    case home
    case logged(Entry, synced: Bool)
    case notice(String)
    case failed(title: String, detail: String, retry: Retry)
}

enum Retry: Equatable {
    case log(at: Int?, source: Source)
    case undo(Entry)

    var isLog: Bool {
        if case .log = self { true } else { false }
    }
}

@MainActor
@Observable
final class WatchModel {
    private(set) var log: WatchLog
    private(set) var screen = Screen.home
    /// Refreshed when the app comes forward, so the count follows the 04:00 rollover.
    private(set) var now: Int
    private let clock: () -> Int
    private let offset: (Int) -> Int
    /// Stretches timed screens in UI tests, which can take longer than a notice stays up.
    private let slowdown: Int
    private var dismissal: Task<Void, Never>?
    private var shownAt = ContinuousClock.now
    private var noticeShownAt = 0
    /// When Undo or "Not now" last took its screen away.
    private var answeredAt: ContinuousClock.Instant?
    /// A tap on the watch face, held until the link is up.
    private var faceTapWaiting = false
    private let transport: any Transport

    #if HEART_CATCH
    private(set) var heart: HeartRules?
    private(set) var heartNotice: String?
    private var heartSession: HeartSession?
    private var ticking: Task<Void, Never>?
    #endif

    init() {
        var clock = { Int(Date().timeIntervalSince1970) }
        var offset = { (at: Int) in TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(at))) }
        var directory = URL.applicationSupportDirectory
        var fake: (any Transport)?
        var seeds: [Int] = []
        var slowdown = 1
        #if DEBUG
        var lateLink: FakeTransport?
        var synced = false
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTest") {
            // 2026-12-24 21:14 UTC.
            let fixed = 1_798_146_840
            clock = { fixed }
            #if HEART_CATCH
            // Heart samples and the session timer run on the real clock.
            if HeartSession.isFake { clock = { Int(Date().timeIntervalSince1970) } }
            #endif
            offset = { _ in 0 }
            slowdown = 30
            // UI tests start as a watch that has synced before, unless they ask for the first launch.
            synced = !arguments.contains("-firstLaunch")
            directory = URL.temporaryDirectory.appendingPathComponent("ui-test")
            if !arguments.contains("-keep") { try? FileManager.default.removeItem(at: directory) }
            let phone = FakeTransport(reachable: !arguments.contains("-offline") && !arguments.contains("-lateLink"))
            if arguments.contains("-lateLink") { lateLink = phone }
            fake = phone
            if arguments.contains("-recentLog") { seeds = [fixed - 5] }
            // Ten today, the most a day holds.
            if arguments.contains("-fullDay") { seeds = (1...10).reversed().map { fixed - $0 * 60 } }
        }
        #endif
        let link = fake == nil ? PhoneLink() : nil
        let transport: any Transport = fake ?? link!
        self.transport = transport
        let store = DiskStore(directory: directory)
        var save: (WatchState) throws -> Void = store.save
        #if DEBUG
        // No room for the first entry, nor ever for an undo.
        if ProcessInfo.processInfo.arguments.contains("-flakyDisk") {
            var first = true
            save = { state in
                if first && !state.pending.isEmpty || state.pending.contains(where: { $0.deleted }) {
                    first = false
                    throw CocoaError(.fileWriteOutOfSpace)
                }
                try store.save(state)
            }
        }
        #endif
        log = WatchLog(state: store.load(), transport: transport, save: save)
        self.clock = clock
        self.offset = offset
        self.slowdown = slowdown
        now = clock()

        #if DEBUG
        // Day 0 is never today, so this says nothing but that the phone has been heard from.
        if synced { log.receive(PhoneStatus(count: 0, lastLoggedAt: 0, day: 0)) }
        // The phone's answer to a new entry lists none: it refused it, or its person is under 14.
        let under14 = arguments.contains("-under14")
        let answer = under14 || arguments.contains("-uncounted")
            ? PhoneStatus(count: 0, lastLoggedAt: 0, day: today, times: [], under14: under14) : nil
        (transport as? FakeTransport)?.onSaved = { [weak self] in self?.log.receive(answer, saved: $0) }
        for seed in seeds {
            _ = log.log(id: UUID().uuidString.lowercased(), at: seed, now: seed, utcOffset: 0, source: .watch)
        }
        // UI tests can't tap a watch face, so they start the way a tap on it does.
        if ProcessInfo.processInfo.arguments.contains("-fromFace") { open(URL(string: "ioi://log")!) }
        if let lateLink {
            Task {
                try? await Task.sleep(for: .seconds(2))
                lateLink.isReachable = true
                linkChanged()
            }
        }
        #endif
        link?.onChange = { [weak self] in self?.linkChanged() }
        link?.onStatus = { [weak self] in self?.log.receive($0, saved: $1) }
        link?.activate()
    }

    var today: Int { dayNumber(at: now, utcOffset: offset(now)) }
    var count: Int { log.count(day: today) }
    var unsynced: Bool { !log.state.pending.isEmpty }
    var dayLine: [Entry]? { log.dayLine(day: today) }
    var underFourteen: Bool { log.state.phone?.under14 == true }
    var refusal: Refusal? { log.refusal }

    /// The watch face button logs in one tap. It saves here, in the app, and Undo is on the next screen.
    func open(_ url: URL) {
        guard url.host == "log" else { return home() }
        if log.mustWaitForPhone { faceTapWaiting = true } else { record() }
    }

    /// A tap on the watch face can launch the app and log before the link to the phone is up.
    private func linkChanged() {
        log.flush()
        if faceTapWaiting && transport.isReady {
            faceTapWaiting = false
            record()
        }
        if transport.isReachable, case .logged(let entry, false) = screen { screen = .logged(entry, synced: true) }
    }

    /// Reaching Undo with VoiceOver takes a few swipes.
    private var undoWindow: Int {
        WKAccessibilityIsVoiceOverRunning() ? 30 : WatchLog.undoWindow
    }

    func refresh() {
        now = clock()
        // With VoiceOver a notice has no timeout, so one left behind is dropped here.
        if case .notice = screen, now - noticeShownAt > 60 { show(.home) }
        log.flush()
        #if HEART_CATCH
        heart?.expire(now: Double(now))
        #endif
    }

    @discardableResult
    func record(at: Int? = nil, source: Source = .watch) -> LogResult {
        now = clock()
        let time = at ?? now
        let result = log.log(id: UUID().uuidString.lowercased(), at: time, now: now, utcOffset: offset(time),
                             source: source)
        switch result {
        case .saved(let entry):
            #if HEART_CATCH
            // Logged another way, so the question has been answered.
            if source != .heartRate { heart?.dismiss() }
            #endif
            WKInterfaceDevice.current().play(.success)
            show(.logged(entry, synced: transport.isReachable), for: undoWindow)
        case .alreadyLogged:
            notice("Already logged")
        case .dayFull:
            notice("That's plenty for today")
        case .refused(let why):
            notice(why.message)
        case .notSaved:
            WKInterfaceDevice.current().play(.failure)
            show(.failed(title: "Not saved", detail: "Nothing was logged. Free up space, then try again.",
                         retry: .log(at: at, source: source)))
        }
        return result
    }

    /// The Log button. Home puts it where Undo and "Not now" were, so a double tap on those must not log.
    func tapLog() {
        if let answeredAt, WatchLog.isSecondTap(after: answeredAt.duration(to: .now)) { return }
        record()
    }

    /// `asked` is when the undo was first asked for, if that wasn't now.
    func undo(_ entry: Entry, asked: Int? = nil) {
        if case .logged = screen, isEndOfDoubleTap { return }
        now = clock()
        if log.undo(entry.id, now: asked ?? now, window: undoWindow) {
            WKInterfaceDevice.current().play(.click)
            answeredAt = .now
            show(.home)
        } else if now - entry.loggedAt > undoWindow {
            show(.home)
        } else {
            WKInterfaceDevice.current().play(.failure)
            show(.failed(title: "Not undone", detail: "The entry is still logged.", retry: .undo(entry)))
        }
    }

    func retry(_ retry: Retry) {
        switch retry {
        case .log(let at, let source): record(at: at, source: source)
        // Asked in time the first time, so trying again still counts.
        case .undo(let entry): undo(entry, asked: entry.loggedAt)
        }
    }

    func home() {
        show(.home)
    }

    /// OK and Close. They sit where Log was, so a double tap on Log must not take the message and Undo away.
    func close() {
        if !isEndOfDoubleTap { home() }
    }

    private var isEndOfDoubleTap: Bool { WatchLog.isSecondTap(after: shownAt.duration(to: .now)) }

    private func notice(_ text: String) {
        WKInterfaceDevice.current().play(.retry)
        // A second log from Siri or the Action button must not take the first one's Undo away.
        // It is still said aloud, or VoiceOver has only the tap.
        if case .logged = screen {
            AccessibilityNotification.Announcement(text).post()
            return
        }
        noticeShownAt = now
        // VoiceOver needs longer than 2 s to get there; OK closes it.
        show(.notice(text), for: WKAccessibilityIsVoiceOverRunning() ? nil : 2)
    }

    private func show(_ next: Screen, for seconds: Int? = nil) {
        dismissal?.cancel()
        screen = next
        shownAt = .now
        guard let seconds else { return }
        dismissal = Task {
            try? await Task.sleep(for: .seconds(seconds * slowdown))
            if !Task.isCancelled { screen = .home }
        }
    }

    #if HEART_CATCH
    var startingSession: Bool { heartSession != nil && heart == nil }

    func startSession() {
        guard heartSession == nil else { return }
        let session = HeartSession()
        heartSession = session
        heartNotice = nil
        session.onEnded = { [weak self] in
            self?.endSession()
            self?.heartNotice = "The system ended the session."
            WKInterfaceDevice.current().play(.failure)
        }
        session.onSample = { [weak self] bpm, at, motion in
            guard let self, heart?.ingest(bpm: bpm, at: at, motion: motion,
                                          now: Date().timeIntervalSince1970) == true else { return }
            // Just logged: the question is answered, and must not take the Undo away.
            if case .logged = screen { heart?.dismiss(); return }
            WKInterfaceDevice.current().play(.notification)
            show(.home)
        }
        Task {
            do {
                try await session.start()
            } catch {
                heartSession = nil
                switch error {
                case HeartSession.Failure.healthDenied:
                    heartNotice = "Heart-rate catch is off. Health access isn't allowed."
                case HeartSession.Failure.motionDenied:
                    heartNotice = "Heart-rate catch is off. Motion access isn't allowed."
                default:
                    heartNotice = "Heart-rate catch couldn't start."
                }
                WKInterfaceDevice.current().play(.failure)
                return
            }
            // The system may have ended it while it was starting.
            guard heartSession === session else { return }
            heart = HeartRules(startedAt: Date().timeIntervalSince1970)
            #if DEBUG
            if HeartSession.isFake { session.replay(until: Date().timeIntervalSince1970) }
            #endif
            ticking = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    let time = Date().timeIntervalSince1970
                    // Writing back only a change: any write redraws the session screen, here once a second.
                    if var rules = heart {
                        #if DEBUG
                        // The fixed series is fed once, so a slow test would look like silence.
                        if HeartSession.isFake { rules.heard(at: time) }
                        #endif
                        rules.expire(now: time)
                        if rules.promptAt != heart?.promptAt || rules.silent != heart?.silent { heart = rules }
                    }
                    if heart?.isOver(now: time) == true {
                        endSession()
                        // The wrist is probably down, so say that it stopped.
                        heartNotice = "The 90-minute session ended."
                        WKInterfaceDevice.current().play(.stop)
                    }
                }
            }
        }
    }

    func endSession() {
        ticking?.cancel()
        heartSession?.stop()
        heartSession = nil
        heart = nil
    }

    func confirmPrompt() {
        guard let at = heart?.confirm(now: Date().timeIntervalSince1970) else { return }
        record(at: Int(at), source: .heartRate)
    }

    func dismissPrompt() {
        answeredAt = .now
        heart?.dismiss()
    }
    #endif
}

extension Refusal {
    /// Shown on the watch itself. Siri says less, since others may hear it.
    var message: String {
        switch self {
        case .notSynced: "Open the iPhone app once to sync."
        case .signedOut: "Sign in on your iPhone."
        case .underAge: "IOI is for ages 14 and up."
        }
    }
}

#if DEBUG
/// Stands in for the phone in UI tests: delivers at once when reachable, never otherwise.
final class FakeTransport: Transport {
    var onSaved: (([String]) -> Void)?
    var isReachable: Bool
    let isReady = true
    var queued: [Entry] = []

    init(reachable: Bool) {
        isReachable = reachable
    }

    func queue(_ entry: Entry) {
        queued.append(entry)
    }

    func sendNow(_ entry: Entry) {
        // Later, as the real callback is: the log is still being changed when this is called.
        Task {
            queued.removeAll { $0.id == entry.id && $0.deleted == entry.deleted }
            onSaved?([entry.deleted ? "\(entry.id.raw)!" : entry.id.raw])
        }
    }
}
#endif
