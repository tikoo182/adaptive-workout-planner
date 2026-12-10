import Foundation

// Sends requests to the workout planner API.
struct WorkoutPlanService {
    let baseURL: URL

    // Fetches the saved workout plan.
    func fetchPlan() async throws -> [PlannedWorkout] {
        try await get("plan")
    }

    // Rebuilds the plan using the saved setup and syncs it through the API.
    func rebuildPlan() async throws -> [PlannedWorkout] {
        var request = URLRequest(url: baseURL.appendingPathComponent("plan/rebuild"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "first_candidate_start": WorkoutFormatting.tomorrowAtSeven(),
            "calendar_events": [],
            "push_uses_rings": false
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode([PlannedWorkout].self, from: data)
    }

    // Fetches completed workouts for the history screen.
    func fetchCompletedWorkouts() async throws -> [CompletedWorkout] {
        try await get("completed-workouts")
    }

    // Fetches the shared workout catalogue and schedule preferences.
    func fetchSettings() async throws -> PlannerSettings {
        try await get("settings")
    }

    // Saves workout definitions and time preferences for both apps.
    func saveSettings(_ settings: PlannerSettings) async throws -> PlannerSettings {
        var request = URLRequest(url: baseURL.appendingPathComponent("settings"))
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(settings)
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(PlannerSettings.self, from: data)
    }

    // Corrects an automatic match in workout history.
    func correctCompletedWorkout(
        id: Int,
        correction: CorrectCompletedWorkoutRequest
    ) async throws -> CompletedWorkout {
        var request = URLRequest(
            url: baseURL.appendingPathComponent("completed-workouts/\(id)")
        )
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(correction)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode(CompletedWorkout.self, from: data)
    }

    // Sends a newly saved Apple Health workout to the backend.
    func uploadHealthKitWorkout(_ workout: HealthKitWorkoutUpload) async throws -> [PlannedWorkout] {
        var request = URLRequest(
            url: baseURL.appendingPathComponent("completed-workouts/healthkit")
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(workout)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode([PlannedWorkout].self, from: data)
    }

    // Logs a workout and returns the rebuilt plan.
    func logCompletedWorkout(
        _ workout: LogCompletedWorkoutRequest
    ) async throws -> [PlannedWorkout] {
        var request = URLRequest(
            url: baseURL.appendingPathComponent("completed-workouts")
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(workout)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)
        return try JSONDecoder().decode([PlannedWorkout].self, from: data)
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        let url = baseURL.appendingPathComponent(path)
        let (data, response) = try await URLSession.shared.data(from: url)
        try validate(response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw WorkoutPlanServiceError(message: "The API returned an invalid response.")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = (try? JSONDecoder().decode(
                APIErrorResponse.self,
                from: data
            ))?.detail ?? "The API returned an error (\(httpResponse.statusCode))."
            throw WorkoutPlanServiceError(message: message)
        }
    }
}

private struct APIErrorResponse: Decodable {
    let detail: String?
}

struct WorkoutPlanServiceError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}


// Minimal workout details sent from HealthKit for server-side matching.
struct HealthKitWorkoutUpload: Encodable {
    let healthkitID: String
    let activityType: String
    let startedAt: String
    let endedAt: String
    let sourceName: String

    enum CodingKeys: String, CodingKey {
        case healthkitID = "healthkit_id"
        case activityType = "activity_type"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case sourceName = "source_name"
    }
}
