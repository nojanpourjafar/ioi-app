import Foundation
import IOIBackend
import IOICore
import IOIWire
import Observation
import UIKit
import UserNotifications
import WatchConnectivity
import WidgetKit

struct FileDisk: Disk {
    let root: URL

    private func url(_ path: String) -> URL { root.appending(path: path) }

    func read(_ path: String) throws -> [UInt8]? {
        do {
            return [UInt8](try Data(contentsOf: url(path)))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func write(_ path: String, _ bytes: [UInt8], _ kind: FileKind) throws {
        var file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let protection: Data.WritingOptions = kind == .state || kind == .friends
            ? .completeFileProtectionUntilFirstUserAuthentication : .completeFileProtection
        try Data(bytes).write(to: file, options: [.atomic, protection])
        if kind != .state {
            // An atomic write makes a new file, so this is set every time.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try file.setResourceValues(values)
        }
    }

    func remove(_ path: String) {
        try? FileManager.default.removeItem(at: url(path))
    }

    func move(_ from: String, to: String) throws {
        try FileManager.default.createDirectory(at: url(to).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url(from), to: url(to))
    }

    func list(_ folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: url(folder).path)) ?? []
    }
}

/// No connection or no answer, as opposed to the server answering with an error.
func isOffline(_ error: any Error) -> Bool { error is URLError }

struct JSONCoder: Coder {
    func encode<T: Encodable>(_ value: T) throws -> [UInt8] { [UInt8](try JSONEncoder().encode(value)) }
    func decode<T: Decodable>(_ type: T.Type, from bytes: [UInt8]) -> T? {
        try? JSONDecoder().decode(type, from: Data(bytes))
    }
}

/// The real clock, notifications and watch connection.
final class PhoneDevice: NSObject, Device, WCSessionDelegate, UNUserNotificationCenterDelegate, @unchecked Sendable {
    @MainActor weak var model: AppModel?

    /// Call once at launch, so nothing sent by the watch is missed.
    func activate() {
        UNUserNotificationCenter.current().delegate = self
        // The background one covers a lock that happens while the app is suspended.
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.protectedDataWillBecomeUnavailableNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(mayLock), name: name, object: nil)
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        MainActor.assumeIsolated { followAccount() }
    }

    /// Signing in finishes after `tellWatch` has run, so the watch is told again when the account changes.
    @MainActor private func followAccount() {
        let before = model?.account
        withObservationTracking { _ = model?.account } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.model?.account != before { self.model?.tellWatch() }
                self.followAccount()
            }
        }
    }

    /// UIKit posts these on the main thread.
    @objc private func mayLock() {
        MainActor.assumeIsolated { model?.forgetContacts() }
    }

    func now() -> Int { Int(Date().timeIntervalSince1970) }
    func utcOffset(at: Int) -> Int { TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: Double(at))) }
    func makeID() -> String { UUID().uuidString.lowercased() }

    func sendToWatch(count: Int, lastLoggedAt: Int, day: Int, saved: [String]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        // Fails when no watch app is installed; the next change sends again.
        var context: [String: Any] = ["count": count, "lastLoggedAt": lastLoggedAt, "day": day, "saved": saved]
        // So the watch can tell which of its marks are still there.
        if let times = MainActor.assumeIsolated({ model?.todayEntries.map(\.occurredAt) }) { context["times"] = times }
        context["under14"] = MainActor.assumeIsolated { model?.isUnderFourteen == true }
        // The watch logs only for someone. Unsaid while that isn't known: it keeps what it last heard.
        switch MainActor.assumeIsolated({ model?.account }) {
        case .ready: context["signedIn"] = true
        case .signedOut, .needsProfile: context["signedIn"] = false
        case .loading, nil: break
        }
        try? WCSession.default.updateApplicationContext(context)
    }

    func showOnWidget(_ day: WidgetDay?) {
        guard WidgetDay.save(day) else { return }
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }

    func notifyNewEntry(_ id: IOIID) {
        let content = UNMutableNotificationContent()
        content.title = "Finish your entry?"
        content.userInfo = ["entry": id.raw]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.raw, content: content, trigger: nil))
    }

    func removeNotification(_ id: IOIID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id.raw])
        center.removeDeliveredNotifications(withIdentifiers: [id.raw])
    }

    func removeAllNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    func requestNotifications() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func eveningNote(day: Int, at: Int?) {
        let center = UNUserNotificationCenter.current()
        let id = "evening-\(day)"
        guard let at else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
            return
        }
        // No body and no sound: it says nothing about anyone.
        let content = UNMutableNotificationContent()
        content.title = "Your day is ready"
        content.userInfo = ["day": day]
        let when = Self.noteTime(at)
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }

    /// Gregorian, and saying so: a bare year from a Buddhist, Japanese or Islamic calendar names another year.
    static func noteTime(_ at: Int) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        var when = calendar.dateComponents([.year, .month, .day, .hour, .minute],
                                           from: Date(timeIntervalSince1970: Double(at)))
        when.calendar = calendar
        return when
    }

    /// WatchConnectivity calls on a background queue; the entry is handled before this returns.
    private func deliver(_ message: [String: Any]) {
        guard let data = message["entry"] as? Data else { return }
        let bytes = [UInt8](data)
        DispatchQueue.main.sync {
            MainActor.assumeIsolated { self.model?.receive(bytes) }
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { deliver(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { deliver(message) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        deliver(message)
        replyHandler([:])
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: (any Error)?) {
        Task { @MainActor in self.model?.tellWatch() }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let raw = response.notification.request.content.userInfo["entry"] as? String {
            Task { @MainActor in self.model?.openEntry = IOIID(raw: raw) }
        }
        if let day = response.notification.request.content.userInfo["day"] as? Int {
            Task { @MainActor in self.model?.openRecap = day }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

extension AppModel {
    /// Build this once, at launch.
    static func live(backend: any Backend) -> AppModel {
        let device = PhoneDevice()
        let model = AppModel(backend: backend, disk: FileDisk(root: .applicationSupportDirectory.appending(path: "data")),
                             coder: JSONCoder(), device: device, newInstallSignsOut: true)
        device.model = model
        device.activate()
        return model
    }

    @discardableResult
    func setSelfie(_ id: IOIID, jpeg: Data) -> Bool { setSelfie(id, jpeg: [UInt8](jpeg)) }

    func selfieURL(_ entry: Entry) -> URL? {
        guard let disk = disk as? FileDisk else { return nil }
        return selfiePath(entry).map { disk.root.appending(path: $0) }
    }
}
