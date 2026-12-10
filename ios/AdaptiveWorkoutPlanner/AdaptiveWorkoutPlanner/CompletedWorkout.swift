import Foundation

// A workout returned by the completed-workout history endpoint.
struct CompletedWorkout: Decodable, Identifiable {
    let recordID: Int?
    let workoutType: String
    let startedAt: String?
    let completedAt: String
    let variant: String?
    let rotationType: String?
    let healthkitID: String?
    let sourceActivity: String?
    let musclesTrained: [String]?
    let customName: String?

    var id: String {
        recordID.map(String.init) ?? "\(completedAt)-\(workoutType)-\(variant ?? "")"
    }

    enum CodingKeys: String, CodingKey {
        case recordID = "id"
        case workoutType = "workout_type"
        case completedAt = "completed_at"
        case startedAt = "started_at"
        case variant
        case rotationType = "rotation_type"
        case healthkitID = "healthkit_id"
        case sourceActivity = "source_activity"
        case musclesTrained = "muscles_trained"
        case customName = "custom_name"
    }
}

// Data sent when logging a workout and rebuilding the plan.
struct LogCompletedWorkoutRequest: Encodable {
    let workoutType: String
    let completedAt: String
    let startedAt: String
    let variant: String?
    let rotationType: String?
    let firstCandidateStart: String
    let calendarEvents: [CalendarEventInput]
    let pushUsesRings: Bool
    let musclesTrained: [String]
    let customName: String?

    enum CodingKeys: String, CodingKey {
        case workoutType = "workout_type"
        case completedAt = "completed_at"
        case startedAt = "started_at"
        case variant
        case rotationType = "rotation_type"
        case firstCandidateStart = "first_candidate_start"
        case calendarEvents = "calendar_events"
        case pushUsesRings = "push_uses_rings"
        case musclesTrained = "muscles_trained"
        case customName = "custom_name"
    }
}

struct CalendarEventInput: Encodable {
    let startsAt: String
    let endsAt: String

    enum CodingKeys: String, CodingKey {
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }
}

// Shared labels and Sonora-local date formatting for the app.
enum WorkoutFormatting {
    static let sonoraTimeZone = TimeZone(identifier: "America/Hermosillo") ?? .current

    static let workoutTypes = [
        "hiit_legs", "push", "run", "legs", "hiit_abs", "pull"
    ]

    static let variantsByWorkout: [String: [String]] = [
        "push": [
            "push_dips",
            "push_pike_russian",
            "push_pike_weighted",
            "push_pike_archer"
        ],
        "pull": [
            "pull_chinups_and_pullups",
            "pull_dead_hangs_and_abs"
        ],
        "legs": [
            "legs_lunges",
            "legs_squats"
        ]
    ]

    nonisolated static func label(_ value: String) -> String {
        value
            .split(separator: "_")
            .map { $0.lowercased() == "hiit" ? "HIIT" : $0.capitalized }
            .joined(separator: " ")
    }

    static func apiDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = sonoraTimeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func tomorrowAtSeven() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = sonoraTimeZone

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let start = calendar.date(
            bySettingHour: 7,
            minute: 0,
            second: 0,
            of: tomorrow
        ) ?? tomorrow
        return apiDate(start)
    }

    static func displayTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.timeZone = sonoraTimeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    static func displayDate(_ value: String) -> String {
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.timeZone = sonoraTimeZone

        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        ]

        var date: Date?
        for format in formats {
            input.dateFormat = format
            if let parsed = input.date(from: value) {
                date = parsed
                break
            }
        }

        guard let date else { return value }

        let output = DateFormatter()
        output.locale = Locale.current
        output.timeZone = sonoraTimeZone
        output.dateFormat = "EEE, MMM d · h:mm a"
        return output.string(from: date)
    }
}


// Classification changes sent when correcting a completed workout.
struct CorrectCompletedWorkoutRequest: Encodable {
    let workoutType: String
    let variant: String?
    let rotationType: String?
    let musclesTrained: [String]
    let customName: String?

    enum CodingKeys: String, CodingKey {
        case workoutType = "workout_type"
        case variant
        case rotationType = "rotation_type"
        case musclesTrained = "muscles_trained"
        case customName = "custom_name"
    }
}
