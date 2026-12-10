// xcode: set sdk=iOS

import SwiftUI

private enum PlannerSheet: String, Identifiable {
    case logWorkout
    case history
    case appleHealth
    case settings

    var id: String { rawValue }
}

struct ContentView: View {
    @State private var isDarkMode = true
    @State private var workouts: [PlannedWorkout] = []
    @State private var plannerSettings = WorkoutSettingsDefaults.value
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var activeSheet: PlannerSheet?
    @Environment(\.scenePhase) private var scenePhase

    private let planService = WorkoutPlanService(
        baseURL: URL(string: "http://192.168.100.42:8000")!
    )

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your next 10 days")
                            .font(.title.bold())

                        Text("A flexible plan that moves with your schedule.")
                            .foregroundStyle(.secondary)
                    }

                    if isLoading {
                        ProgressView("Loading your plan…")
                            .frame(maxWidth: .infinity)
                    } else if let errorMessage {
                        VStack(spacing: 12) {
                            Text(errorMessage)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)

                            Button {
                                Task { await loadPlan() }
                            } label: {
                                Label("Try again", systemImage: "arrow.clockwise")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    } else if let nextWorkout = workouts.first {
                        nextWorkoutCard(for: nextWorkout)

                        if workouts.count > 1 {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Coming up")
                                    .font(.title2.bold())

                                ForEach(Array(workouts.dropFirst())) { workout in
                                    workoutRow(
                                        name: workoutName(workout.workoutType),
                                        detail: workoutDetail(for: workout),
                                        symbol: symbol(for: workout)
                                    )
                                }
                            }
                        }
                    } else {
                        Text("No upcoming workouts are saved in the plan yet.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding()
            }
            .refreshable { await loadPlan() }
            .navigationTitle("Workout Planner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        activeSheet = .history
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("Workout history")

                    Button {
                        activeSheet = .appleHealth
                    } label: {
                        Image(systemName: "heart.fill")
                    }
                    .accessibilityLabel("Apple Health workouts")

                    Button {
                        activeSheet = .logWorkout
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Log a workout")

                    Button {
                        activeSheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Workout settings")
                }
            }
        }
        .preferredColorScheme(isDarkMode ? .dark : .light)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    isDarkMode.toggle()
                } label: {
                    Image(systemName: isDarkMode ? "sun.max.fill" : "moon.fill")
                }
                .accessibilityLabel(
                    isDarkMode ? "Switch to light mode" : "Switch to dark mode"
                )
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .logWorkout:
                LogWorkoutView(planService: planService) { updatedPlan in
                    workouts = updatedPlan
                    errorMessage = nil
                }
                .preferredColorScheme(isDarkMode ? .dark : .light)
            case .history:
                WorkoutHistoryView(planService: planService) { updatedPlan in
                    workouts = updatedPlan
                }
                    .preferredColorScheme(isDarkMode ? .dark : .light)
            case .appleHealth:
                HealthKitWorkoutImportView(planService: planService) { updatedPlan in
                    workouts = updatedPlan
                    errorMessage = nil
                }
                .preferredColorScheme(isDarkMode ? .dark : .light)
            case .settings:
                WorkoutSettingsView(planService: planService) { updatedPlan in
                    workouts = updatedPlan
                    errorMessage = nil
                    Task {
                        if let settings = try? await planService.fetchSettings() {
                            plannerSettings = settings
                        }
                    }
                }
                    .preferredColorScheme(isDarkMode ? .dark : .light)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active,
                  UserDefaults.standard.bool(forKey: "healthKitAutoSyncEnabled")
            else {
                return
            }
            Task {
                await HealthKitWorkoutStore.shared.startAutomaticSync(
                    using: planService
                )
            }
        }
        .task {
            await loadPlan()
            if let settings = try? await planService.fetchSettings() {
                plannerSettings = settings
            }
            if UserDefaults.standard.bool(forKey: "healthKitAutoSyncEnabled") {
                await HealthKitWorkoutStore.shared.startAutomaticSync(
                    using: planService
                )
            }
        }
    }

    // Loads the saved plan from the API.
    @MainActor
    private func loadPlan() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            workouts = try await planService.fetchPlan()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "Could not load the plan. Check the API connection."
        }
    }

    private func nextWorkoutCard(for workout: PlannedWorkout) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("UP NEXT", systemImage: "sparkles")
                .font(.caption.bold())

            Text(workoutName(workout.workoutType))
                .font(.largeTitle.bold())

            Label(WorkoutFormatting.displayDate(workout.startsAt), systemImage: "clock")
                .font(.headline)

            if let variant = workout.variant {
                Text(WorkoutFormatting.label(variant))
                    .font(.subheadline)
                    .opacity(0.9)
            }

            if workout.usesRings {
                Label("Uses rings", systemImage: "circle.grid.2x2.fill")
                    .font(.subheadline)
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(
            LinearGradient(
                colors: [.indigo, .blue],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24)
        )
    }

    private func workoutRow(
        name: String,
        detail: String,
        symbol: String
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.indigo)
                .frame(width: 44, height: 44)
                .background(.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.headline)

                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
    }

    @MainActor
    private func workoutDetail(for workout: PlannedWorkout) -> String {
        let variant = workout.variant.map(WorkoutFormatting.label)
        return ([variant, WorkoutFormatting.displayDate(workout.startsAt)])
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private func symbol(for workout: PlannedWorkout) -> String {
        if workout.workoutType == "run" {
            return "figure.run"
        }
        if workout.workoutType.hasPrefix("hiit") {
            return "flame.fill"
        }
        return "figure.strengthtraining.traditional"
    }

    private func workoutName(_ id: String) -> String {
        plannerSettings.workouts.first(where: { $0.id == id })?.name ?? WorkoutFormatting.label(id)
    }
}

#Preview {
    ContentView()
}
