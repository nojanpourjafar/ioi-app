#if HEART_CATCH
import CoreMotion
import Foundation
import HealthKit
import SpikeDetector
import WatchKit

/// Feeds live heart rate and motion while a workout session keeps the app running. Nothing is saved.
@MainActor
final class HeartSession: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    enum Failure: Error { case healthDenied, motionDenied }

    var onSample: ((_ bpm: Double, _ at: Double, _ motion: MotionState) -> Void)?
    var onEnded: (() -> Void)?

    private let store = HKHealthStore()
    private let activity = CMMotionActivityManager()
    private var motion = MotionState.unknown
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    private static var recovery: Task<Void, Never>?

    /// A session left running by a crash is ended and thrown away: what was heard before the crash is gone.
    static func discardOrphan() {
        recovery = Task {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let store = HKHealthStore()
                store.recoverActiveWorkoutSession { session, _ in
                    withExtendedLifetime(store) {
                        session?.end()
                        session?.associatedWorkoutBuilder().discardWorkout()
                    }
                    done.resume()
                }
            }
        }
    }

    func start() async throws {
        #if DEBUG
        if Self.isFake { return }
        #endif
        // Or the new session could be the one recovered and ended.
        await Self.recovery?.value
        try await store.requestAuthorization(toShare: [HKObjectType.workoutType()],
                                             read: [HKQuantityType(.heartRate)])
        // Read access is never disclosed; a refused read just delivers no samples.
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            throw Failure.healthDenied
        }
        // Ask now: without motion nothing ever prompts, and a later refusal would go unnoticed.
        if CMMotionActivityManager.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                activity.queryActivityStarting(from: Date(), to: Date(), to: .main) { _, _ in done.resume() }
            }
        }
        let motionAccess = CMMotionActivityManager.authorizationStatus()
        guard motionAccess != .denied, motionAccess != .restricted else { throw Failure.motionDenied }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        session.delegate = self
        builder.delegate = self
        self.session = session
        self.builder = builder

        session.startActivity(with: Date())
        do {
            try await builder.beginCollection(at: Date())
        } catch {
            stop()
            throw error
        }
        // The system may have ended it meanwhile; don't leave motion updates running.
        guard self.session === session else { return }
        activity.startActivityUpdates(to: .main) { [weak self] update in
            guard let update else { return }
            let state: MotionState = update.walking || update.running || update.cycling || update.automotive
                ? .moving : update.stationary ? .stationary : .unknown
            MainActor.assumeIsolated { self?.motion = state }
        }
    }

    func stop() {
        activity.stopActivityUpdates()
        session?.end()
        builder?.discardWorkout()
        session = nil
        builder = nil
        motion = .unknown
    }

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let statistics = workoutBuilder.statistics(for: type),
              let quantity = statistics.mostRecentQuantity(),
              let time = statistics.mostRecentQuantityDateInterval()?.end else { return }
        let bpm = quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let at = time.timeIntervalSince1970
        Task { @MainActor in self.onSample?(bpm, at, self.motion) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        ended(ObjectIdentifier(workoutSession))
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        ended(ObjectIdentifier(workoutSession))
    }

    /// Ended by the system, not by `stop()`, which has already let go of the session.
    private nonisolated func ended(_ id: ObjectIdentifier) {
        Task { @MainActor in
            guard let session = self.session, ObjectIdentifier(session) == id else { return }
            self.stop()
            self.onEnded?()
        }
    }
}

/// watchOS calls this when the app is relaunched after crashing during a workout session.
final class WorkoutRecovery: NSObject, WKApplicationDelegate {
    func handleActiveWorkoutRecovery() {
        HeartSession.discardOrphan()
    }
}

#if DEBUG
extension HeartSession {
    /// UI tests have no sensors: no HealthKit or motion, a fixed series instead.
    static let isFake = ProcessInfo.processInfo.arguments.contains("-fakeHeart")

    func replay(until now: Double) {
        for sample in HeartRules.testSeries(until: now) { onSample?(sample.bpm, sample.at, .stationary) }
    }
}
#endif
#endif
