//
//  PlannedWorkout.swift
//  AdaptiveWorkoutPlanner
//
//  Created by Gabriel Nava Luna on 15/11/26.
//

import Foundation

struct PlannedWorkout: Decodable, Identifiable {
    let workoutType: String
    let rotationType: String
    let variant: String?
    let startsAt: String
    let usesRings: Bool
    let durationMinutes: Int?

    var id: String {
        "\(workoutType)-\(startsAt)"
    }

    enum CodingKeys: String, CodingKey {
        case workoutType = "workout_type"
        case rotationType = "rotation_type"
        case variant
        case startsAt = "starts_at"
        case usesRings = "uses_rings"
        case durationMinutes = "duration_minutes"
    }
}
