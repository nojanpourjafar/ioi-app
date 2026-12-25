import Foundation
import IOICore
import WatchConnectivity

/// The watch end of WatchConnectivity. Messages are `["entry": JSON of Entry]`.
@MainActor
final class PhoneLink: NSObject, Transport, WCSessionDelegate {
    var onChange: (() -> Void)?
    var onDelivered: ((Entry) -> Void)?
    var onStatus: ((PhoneStatus) -> Void)?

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
        // A failure needs no handling: the queued transfer is what clears the outbox.
        session.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    private nonisolated static func message(_ entry: Entry) -> [String: Any]? {
        (try? JSONEncoder().encode(entry)).map { ["entry": $0] }
    }

    private nonisolated static func entry(_ message: [String: Any]) -> Entry? {
        (message["entry"] as? Data).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    private nonisolated static func status(_ context: [String: Any]) -> PhoneStatus? {
        guard let count = context["count"] as? Int, let last = context["lastLoggedAt"] as? Int,
              let day = context["day"] as? Int else { return nil }
        return PhoneStatus(count: count, lastLoggedAt: last, day: day)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        let status = Self.status(session.receivedApplicationContext)
        Task { @MainActor in
            if let status { self.onStatus?(status) }
            self.onChange?()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.onChange?() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let status = Self.status(applicationContext) else { return }
        Task { @MainActor in self.onStatus?(status) }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer,
                             error: (any Error)?) {
        // A failed transfer stays in the outbox and goes again at the next activation or reachability change.
        guard error == nil, let entry = Self.entry(userInfoTransfer.userInfo) else { return }
        Task { @MainActor in self.onDelivered?(entry) }
    }
}
