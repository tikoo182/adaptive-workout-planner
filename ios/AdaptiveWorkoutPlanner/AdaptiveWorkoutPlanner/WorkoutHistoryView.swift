import SwiftUI

struct WorkoutHistoryView: View {
    let planService: WorkoutPlanService
    let onPlanUpdated: ([PlannedWorkout]) -> Void

    @State private var workouts: [CompletedWorkout] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var workoutToCorrect: CompletedWorkout?

    private var newestFirst: [CompletedWorkout] {
        workouts.sorted { $0.completedAt > $1.completedAt }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && workouts.isEmpty {
                    ProgressView("Loading workout history…")
                } else if let errorMessage, workouts.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(errorMessage)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Button("Try again") {
                            Task { await loadHistory() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.indigo)
                    }
                    .padding(28)
                } else if workouts.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "figure.cooldown")
                            .font(.system(size: 42))
                            .foregroundStyle(.indigo)
                        Text("Your history starts here")
                            .font(.title3.bold())
                        Text("Completed workouts will appear here after you log them.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                    .padding(28)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(newestFirst) { workout in
                                historyCard(workout)
                            }
                        }
                        .padding()
                    }
                    .refreshable { await loadHistory() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Workout history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadHistory() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh workout history")
                }
            }
            .task { await loadHistory() }
            .sheet(item: $workoutToCorrect) { workout in
                CompletedWorkoutCorrectionView(
                    workout: workout,
                    planService: planService
                ) {
                    await loadHistory()
                    if let plan = try? await planService.fetchPlan() {
                        onPlanUpdated(plan)
                    }
                }
            }
        }
    }

    private func historyCard(_ workout: CompletedWorkout) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol(for: workout.workoutType))
                .font(.title3)
                .foregroundStyle(.indigo)
                .frame(width: 48, height: 48)
                .background(.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 15))

            VStack(alignment: .leading, spacing: 5) {
                Text(workout.customName ?? WorkoutFormatting.label(workout.workoutType))
                    .font(.headline)

                if let variant = workout.variant {
                    Text(WorkoutFormatting.label(variant))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let muscles = workout.musclesTrained, !muscles.isEmpty {
                    Text("Muscles: " + muscles.map(WorkoutFormatting.label).joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(workout.startedAt.map {
                    "\(WorkoutFormatting.displayDate($0)) – \(WorkoutFormatting.displayDate(workout.completedAt))"
                } ?? WorkoutFormatting.displayDate(workout.completedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(workout.rotationType.map {
                    "Counts toward \(WorkoutFormatting.label($0))"
                } ?? "Extra workout")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.indigo)
            }

            Spacer(minLength: 0)

            if workout.recordID != nil {
                Button { workoutToCorrect = workout } label: {
                    Image(systemName: "pencil.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.indigo)
                }
                .accessibilityLabel("Correct workout")
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func symbol(for workoutType: String) -> String {
        if workoutType == "run" { return "figure.run" }
        if workoutType.hasPrefix("hiit") { return "flame.fill" }
        return "figure.strengthtraining.traditional"
    }

    @MainActor
    private func loadHistory() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            workouts = try await planService.fetchCompletedWorkouts()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "Could not load completed workouts."
        }
    }
}
