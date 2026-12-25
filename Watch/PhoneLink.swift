import Foundation
import IOICore
import WatchConnectivity

/// The watch end of WatchConnectivity. Messages are `["entry": JSON of Entry]`.
@MainActor
final class PhoneLink: NSObject, Transport, WCSessionDelegate {
    var onChange: (() -> Void)?
    var onStatus: ((PhoneStatus, _ saved: [String]) -> Void)?

    private let session = WCSession.default

    func activate() {
        session.delegate = self
        session.activate()
    }

    var isReady: Bool { session.activationState == .activated }
    var isReachable: Bool { session.isReachable }
    var queued: [Entry] { session.outstandingUserInfoTransfers.compactMap { Self.entry($0.userInfo) } }

    func queue(_ entry: Entry) {
        guard let message = Self.message(entry) else { return }
        session.transferUserInfo(message)
    }

    func sendNow(_ entry: Entry) {
        guard let message = Self.message(entry) else { return }
        // A failure needs no handling: the entry stays in the outbox until the phone confirms it.
        session.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    private nonisolated static func message(_ entry: Entry) -> [String: Any]? {
        (try? JSONEncoder().encode(entry)).map { ["entry": $0] }
    }

    private nonisolated static func entry(_ message: [String: Any]) -> Entry? {
        (message["entry"] as? Data).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    private nonisolated static func status(_ context: [String: Any]) -> (PhoneStatus, [String])? {
        guard let count = context["count"] as? Int, let last = context["lastLoggedAt"] as? Int,
              let day = context["day"] as? Int else { return nil }
        return (PhoneStatus(count: count, lastLoggedAt: last, day: day, times: context["times"] as? [Int],
                            under14: context["under14"] as? Bool, signedIn: context["signedIn"] as? Bool),
                context["saved"] as? [String] ?? [])
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        let status = Self.status(session.receivedApplicationContext)
        Task { @MainActor in
            if let (status, saved) = status { self.onStatus?(status, saved) }
            self.onChange?()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.onChange?() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let (status, saved) = Self.status(applicationContext) else { return }
        Task { @MainActor in self.onStatus?(status, saved) }
    }
}
