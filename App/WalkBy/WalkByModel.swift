import IOIWire
import Observation
import UIKit
import WalkBy

/// Runs walk-by while its screen is open: events into the engine, its effects out to Bluetooth, the screen and disk.
@MainActor @Observable
final class WalkByModel {
    /// What the match screen shows. `logged` is nil when nothing was logged: the practice person,
    /// or a match opened again from the list.
    struct Found {
        let match: Match
        let logged: LogResult?
    }

    static let ranOut = "Your press ran out. Act normal."

    private(set) var engine: Engine
    var found: Found?
    /// Goes up with each new match, for the haptic.
    private(set) var matchCount = 0
    /// Until the next press.
    private(set) var pressRanOut = false
    private(set) var notice: String?
    private var practice: Practice?

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private let path: String
    @ObservationIgnored private let name: String
    /// Nil in the demo the UI tests run, which asks for no system permissions.
    @ObservationIgnored private let radio: WalkByRadio?
    @ObservationIgnored private var queue: [Engine.Event] = []
    @ObservationIgnored private var draining = false
    @ObservationIgnored private var radiosOn = false
    @ObservationIgnored private var noticeUntil = Date.distantPast
    @ObservationIgnored private var ticking: Task<Void, Never>?

    /// Nil without an account, or when the file can't be read now, so that nothing is written over it.
    init?(app: AppModel) {
        guard case .ready(let profile) = app.account else { return nil }
        // In the account's folder, so deleting the account erases it too.
        let path = "accounts/\(profile.id.raw)/walkby"
        let saved: [UInt8]?
        do { saved = try app.disk.read(path) } catch { return nil }
        var loaded = saved.flatMap { try? Engine(saved: Data($0)) }
        if loaded == nil {
            // A damaged file is renamed and kept, as the rest of the app does.
            if saved != nil { try? app.disk.move(path, to: "\(path).damaged-\(app.device.now())") }
            loaded = try? Engine(saved: nil)
        }
        guard let loaded else { return nil }
        self.app = app
        self.path = path
        name = profile.name
        engine = loaded
        radio = isDemoRun ? nil : WalkByRadio(tuning: loaded.tuning)
        radio?.onEvent = { [weak self] event in self?.send(event) }
        // The display name may have changed since the last visit.
        if isAdult { confirmAdult() }
        // Drops matches older than a day before the list is shown.
        send(.tick)

        let interval = loaded.tuning.tickInterval
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                self?.beat()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    /// Walk-by stays shut until this is true. The app lets in people from 14, this only adults.
    var isAdult: Bool { engine.profile?.isAdult == true }

    var bluetoothProblem: String? { radio?.problem }

    /// iOS stops the radios in the background and does not promise to restart them, so do both here.
    var isInBackground = false {
        didSet { follow() }
    }

    var practiceOn: Bool {
        get { practice != nil }
        set {
            guard newValue != practiceOn else { return }
            if newValue {
                practice = try? Practice()
                engine.practiceOn = practice != nil
                send(.tick)
            } else {
                practice = nil
                engine.practiceOn = false
                send(.linkClosed(Practice.link))
            }
        }
    }

    func confirmAdult() {
        send(.setProfile(WalkProfile(isAdult: true, firstName: name)))
    }

    /// Effects are carried out in order. Events raised meanwhile wait their turn.
    func send(_ event: Engine.Event) {
        queue.append(event)
        guard !draining else { return }
        draining = true
        defer { draining = false }
        while !queue.isEmpty {
            let next = queue.removeFirst()
            let now = Date()
            let effects = engine.handle(next, at: now)
            for effect in effects { run(effect) }
            queue += practice?.respond(to: effects, at: now, isOn: engine.isOn) ?? []
            follow()
        }
    }

    /// Leaving the screen: the radios go off and a live press is dropped.
    func stop() {
        ticking?.cancel()
        send(.setOn(false))
    }

    /// Both pressed. What this adds to the day is an ordinary IOI, with nothing about the other person in it.
    /// A refusal (too soon, day full) still shows the match.
    func matched(_ match: Match) {
        // The practice person isn't someone you noticed.
        found = Found(match: match, logged: match.id == Practice.identity ? nil : app.log())
        matchCount += 1
        pressRanOut = false
    }

    private func beat() {
        let now = Date()
        send(.tick)
        radio?.tick()
        if notice != nil, now > noticeUntil { notice = nil }
    }

    /// Radios and the screen timer follow the on switch, and rest while the app is in the background.
    private func follow() {
        let wanted = engine.isOn && !isInBackground
        if wanted != radiosOn {
            radiosOn = wanted
            if wanted { radio?.start() } else { radio?.stop() }
            UIApplication.shared.isIdleTimerDisabled = wanted
        }
        if engine.pressUntil != nil || !engine.isOn { pressRanOut = false }
        // Blocked or expired.
        if let shown = found?.match, !engine.matches.contains(where: { $0.id == shown.id }) { found = nil }
    }

    private func run(_ effect: Engine.Effect) {
        switch effect {
        case let .send(link, data):
            radio?.send(data, on: link)
        case let .close(link, retryAfter):
            radio?.close(link, retryAfter: retryAfter)
        case let .matched(match):
            matched(match)
        case .pressEnded:
            // A check that began in the last second can still turn into a match.
            Task {
                try? await Task.sleep(for: .seconds(2))
                guard engine.isOn, engine.pressUntil == nil, !engine.pressMatched else { return }
                pressRanOut = true
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                UIAccessibility.post(notification: .announcement, argument: Self.ranOut)
            }
        case let .refused(reason):
            notice = text(for: reason)
            noticeUntil = Date().addingTimeInterval(6)
        case let .save(data):
            do {
                // Sealed: unreadable while the iPhone is locked, and kept out of backups.
                try app.disk.write(path, [UInt8](data), .sealed)
            } catch {
                notice = "Couldn't save. Free some space on this iPhone."
                noticeUntil = Date().addingTimeInterval(6)
            }
        }
    }

    private func text(for reason: Refusal) -> String {
        switch reason {
        case .notSetUp: "Confirm your age first."
        case .badProfile: "Your display name can't be used for walk-by."
        case .off: "Walk-by is off."
        case .alreadyPressed: "Already pressed."
        case let .limit(until):
            "Three an hour. Next one in \(max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))) min."
        }
    }
}
