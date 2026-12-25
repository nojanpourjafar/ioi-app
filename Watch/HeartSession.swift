#if HEART_CATCH
import CoreMotion
import Foundation
import HealthKit
import SpikeDetector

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

    func start() async throws {
        try await store.requestAuthorization(toShare: [HKObjectType.workoutType()],
                                             read: [HKQuantityType(.heartRate)])
        // Read access is never disclosed; a refused read just delivers no samples.
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            throw Failure.healthDenied
        }
        guard CMMotionActivityManager.authorizationStatus() != .denied else { throw Failure.motionDenied }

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
// shortcut: a session orphaned by a crash is not recovered; add recoverActiveWorkoutSession if crashes show up.
#endif
