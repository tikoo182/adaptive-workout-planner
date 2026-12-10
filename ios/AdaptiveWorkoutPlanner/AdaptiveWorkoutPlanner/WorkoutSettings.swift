import Foundation

// A workout a user can include in their personal catalogue.
struct WorkoutDefinition: Codable, Identifiable {
    var id: String
    var name: String
    var category: String
    var variants: [String]
    var variantMuscles: [String: [String]] = [:]
    var variantUsesRings: [String: Bool] = [:]
    var muscles: [String]
    var usesRings: Bool
    var isHIIT: Bool = false
    var enabled: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, category, variants, muscles, enabled
        case variantMuscles = "variant_muscles"
        case variantUsesRings = "variant_uses_rings"
        case usesRings = "uses_rings"
        case isHIIT = "is_hiit"
    }
}

// Scheduling constraints shared by the iPhone app and web app.
struct PlannerTimingSettings: Codable {
    var earliestStart: String
    var latestStart: String
    var eveningStart: String
    var latestRingMorningStart: String
    var latestNonRingMorningStart: String
    var latestHiitStart: String
    var workoutDurationMinutes: Int
    var calendarBufferMinutes: Int
    var maxConsecutiveWorkoutDays: Int
    var muscleRecoveryDays: Int
    var preferSundayRuns: Bool = false

    enum CodingKeys: String, CodingKey {
        case earliestStart = "earliest_start"
        case latestStart = "latest_start"
        case eveningStart = "evening_start"
        case latestRingMorningStart = "latest_ring_morning_start"
        case latestNonRingMorningStart = "latest_non_ring_morning_start"
        case latestHiitStart = "latest_hiit_start"
        case workoutDurationMinutes = "workout_duration_minutes"
        case calendarBufferMinutes = "calendar_buffer_minutes"
        case maxConsecutiveWorkoutDays = "max_consecutive_workout_days"
        case muscleRecoveryDays = "muscle_recovery_days"
        case preferSundayRuns = "prefer_sunday_runs"
    }
}

// The planner's shared workout catalogue, rotation, and time preferences.
struct PlannerSettings: Codable {
    var workouts: [WorkoutDefinition]
    var rotation: [String]
    var timing: PlannerTimingSettings
    var muscleGroups: [String]

    enum CodingKeys: String, CodingKey {
        case workouts, rotation, timing
        case muscleGroups = "muscle_groups"
    }
}

// Muscle groups available for workout definitions and history corrections.
enum WorkoutSettingsDefaults {
    static let muscleGroups = [
        "chest", "back", "shoulders", "biceps", "triceps", "forearms",
        "core", "glutes", "quadriceps", "hamstrings", "calves"
    ]

    static let value = PlannerSettings(
        workouts: [
            WorkoutDefinition(id: "hiit_legs", name: "HIIT Legs", category: "cardio", variants: [], muscles: ["quadriceps", "glutes", "hamstrings"], usesRings: false, isHIIT: true, enabled: true),
            WorkoutDefinition(id: "push", name: "Push", category: "strength", variants: ["push_dips", "push_pike_russian", "push_dips", "push_pike_weighted", "push_pike_archer"], variantMuscles: ["push_dips": ["chest", "shoulders", "triceps"], "push_pike_russian": ["shoulders", "triceps"], "push_pike_weighted": ["shoulders", "triceps"], "push_pike_archer": ["chest", "shoulders", "triceps"]], variantUsesRings: ["push_dips": true, "push_pike_russian": false, "push_pike_weighted": false, "push_pike_archer": false], muscles: ["chest", "shoulders", "triceps"], usesRings: false, enabled: true),
            WorkoutDefinition(id: "run", name: "Run", category: "cardio", variants: [], muscles: ["quadriceps", "hamstrings", "glutes", "calves"], usesRings: false, enabled: true),
            WorkoutDefinition(id: "legs", name: "Legs", category: "strength", variants: ["legs_lunges", "legs_squats"], variantMuscles: ["legs_lunges": ["quadriceps", "glutes", "hamstrings"], "legs_squats": ["quadriceps", "glutes", "hamstrings", "core"]], muscles: ["quadriceps", "glutes", "hamstrings"], usesRings: false, enabled: true),
            WorkoutDefinition(id: "hiit_abs", name: "HIIT Abs", category: "cardio", variants: [], muscles: ["core"], usesRings: false, isHIIT: true, enabled: true),
            WorkoutDefinition(id: "pull", name: "Pull", category: "strength", variants: ["pull_chinups_and_pullups", "pull_dead_hangs_and_abs"], variantMuscles: ["pull_chinups_and_pullups": ["back", "biceps", "forearms"], "pull_dead_hangs_and_abs": ["back", "forearms", "core"]], variantUsesRings: ["pull_chinups_and_pullups": true, "pull_dead_hangs_and_abs": true], muscles: ["back", "biceps", "forearms"], usesRings: true, enabled: true)
        ],
        rotation: ["hiit_legs", "push", "run", "legs", "hiit_abs", "pull"],
        timing: PlannerTimingSettings(
            earliestStart: "07:00", latestStart: "20:00", eveningStart: "17:30",
            latestRingMorningStart: "09:00", latestNonRingMorningStart: "11:00",
            latestHiitStart: "09:00", workoutDurationMinutes: 60,
            calendarBufferMinutes: 60, maxConsecutiveWorkoutDays: 3,
            muscleRecoveryDays: 1, preferSundayRuns: false
        ),
        muscleGroups: muscleGroups
    )
}
