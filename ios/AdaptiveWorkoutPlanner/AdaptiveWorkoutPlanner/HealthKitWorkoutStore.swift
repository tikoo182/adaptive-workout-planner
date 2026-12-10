import Combine
import HealthKit

// Reads recent workout sessions from Apple Health.
@MainActor
final class HealthKitWorkoutStore: ObservableObject {
    @Published private(set) var workouts: [HKWorkout] = []
    @Published private(set) var isAvailable = HKHealthStore.isHealthDataAvailable()
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var isAutoSyncEnabled = UserDefaults.standard.bool(
        forKey: "healthKitAutoSyncEnabled"
    )
    @Published private(set) var isSyncing = false

    static let shared = HealthKitWorkoutStore()

    private let healthStore = HKHealthStore()
    private var isUploading = false
    private var uploadRequestedAgain = false
    private var observerQuery: HKObserverQuery?
    private var planService: WorkoutPlanService?

    // Requests access to workout sessions, then loads recent entries.
    func requestAccessAndLoad() async {
        guard isAvailable else {
            errorMessage = "Apple Health data is not available on this device."
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let workoutType = HKObjectType.workoutType()
            try await healthStore.requestAuthorization(
                toShare: [],
                read: [workoutType]
            )
            workouts = try await queryRecentWorkouts()
        } catch {
            errorMessage = "Could not read Apple Health workouts. Check Health access and try again."
        }
    }

    // Refreshes workout entries after access has been requested.
    func loadRecentWorkouts() async {
        guard isAvailable else {
            errorMessage = "Apple Health data is not available on this device."
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            workouts = try await queryRecentWorkouts()
        } catch {
            errorMessage = "Could not load Apple Health workouts. Try again."
        }
    }

    // Starts HealthKit background delivery and uploads workouts as Watch syncs them.
    func startAutomaticSync(using service: WorkoutPlanService) async {
        guard isAvailable else { return }
        planService = service
        errorMessage = nil
        do {
            try await healthStore.requestAuthorization(
                toShare: [],
                read: [HKObjectType.workoutType()]
            )
            try await healthStore.enableBackgroundDelivery(
                for: HKObjectType.workoutType(),
                frequency: .immediate
            )
            if UserDefaults.standard.object(forKey: "healthKitAutoSyncStartedAt") == nil {
                UserDefaults.standard.set(Date(), forKey: "healthKitAutoSyncStartedAt")
            }
            isAutoSyncEnabled = true
            UserDefaults.standard.set(true, forKey: "healthKitAutoSyncEnabled")
            guard observerQuery == nil else {
                await uploadRecentWorkouts()
                return
            }

            let query = HKObserverQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: nil
            ) { [weak self] _, completion, _ in
                Task { @MainActor in
                    await self?.uploadRecentWorkouts()
                    completion()
                }
            }
            observerQuery = query
            healthStore.execute(query)
            await uploadRecentWorkouts()
        } catch {
            errorMessage = "Automatic Apple Health sync could not start. Check Health access."
        }
    }

    // Retries recent uploads safely; the backend deduplicates by HealthKit UUID.
    private func uploadRecentWorkouts() async {
        guard let planService else { return }
        guard !isUploading else {
            uploadRequestedAgain = true
            return
        }

        isUploading = true
        isSyncing = true
        errorMessage = nil
        defer {
            isUploading = false
            isSyncing = false
            if uploadRequestedAgain {
                uploadRequestedAgain = false
                Task { await uploadRecentWorkouts() }
            }
        }

        do {
            var uploadedIDs = Set(
                UserDefaults.standard.stringArray(forKey: "healthKitUploadedIDs") ?? []
            )
            let syncStartedAt = UserDefaults.standard.object(
                forKey: "healthKitAutoSyncStartedAt"
            ) as? Date ?? .distantPast
            for workout in try await queryRecentWorkouts()
            where workout.endDate >= syncStartedAt {
                let workoutID = workout.uuid.uuidString
                guard !uploadedIDs.contains(workoutID) else { continue }
                guard let activity = normalizedActivity(workout.workoutActivityType) else { continue }
                let upload = HealthKitWorkoutUpload(
                    healthkitID: workoutID,
                    activityType: activity,
                    startedAt: WorkoutFormatting.apiDate(workout.startDate),
                    endedAt: WorkoutFormatting.apiDate(workout.endDate),
                    sourceName: workout.sourceRevision.source.name
                )
                _ = try await planService.uploadHealthKitWorkout(upload)
                uploadedIDs.insert(workoutID)
                UserDefaults.standard.set(
                    Array(uploadedIDs),
                    forKey: "healthKitUploadedIDs"
                )
            }
        } catch {
            errorMessage = "A Watch workout could not sync yet. It will retry the next time Apple Health updates."
        }
    }

    // Uses broad labels because Apple Watch workout names do not identify planner variants.
    private func normalizedActivity(_ activity: HKWorkoutActivityType) -> String? {
        switch activity {
        case .yoga: return nil
        case .running: return "running"
        case .highIntensityIntervalTraining: return "hiit"
        case .traditionalStrengthTraining, .functionalStrengthTraining:
            return "strength_training"
        case .gymnastics: return "gymnastics"
        case .crossTraining: return "cross_training"
        default: return nil
        }
    }

    private func queryRecentWorkouts() async throws -> [HKWorkout] {
        let workoutType = HKObjectType.workoutType()
        let startDate = Calendar.current.date(
            byAdding: .day,
            value: -30,
            to: Date()
        ) ?? Date()
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: nil,
            options: .strictStartDate
        )
        let sort = NSSortDescriptor(
            key: HKSampleSortIdentifierStartDate,
            ascending: true
        )

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKWorkout], Error>) in
            let query = HKSampleQuery(
                sampleType: workoutType,
                predicate: predicate,
                limit: 500,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(
                        returning: samples as? [HKWorkout] ?? []
                    )
                }
            }
            healthStore.execute(query)
        }
    }
}
