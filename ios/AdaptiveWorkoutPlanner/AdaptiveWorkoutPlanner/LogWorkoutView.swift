import SwiftUI

struct LogWorkoutView: View {
    @Environment(\.dismiss) private var dismiss

    let planService: WorkoutPlanService
    let onSaved: ([PlannedWorkout]) -> Void
    private let healthActivityDescription: String?

    @State private var workoutType: String
    @State private var rotationSelection: String
    @State private var variant = ""
    @State private var settings: PlannerSettings?
    @State private var musclesTrained = Set<String>()
    @State private var customName = ""
    @State private var startedAt: Date
    @State private var completedAt: Date
    @State private var hasCustomEndTime = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        planService: WorkoutPlanService,
        initialWorkoutType: String = "hiit_legs",
        initialCompletedAt: Date = Date(),
        initialStartedAt: Date? = nil,
        healthActivityDescription: String? = nil,
        onSaved: @escaping ([PlannedWorkout]) -> Void
    ) {
        self.planService = planService
        self.onSaved = onSaved
        self.healthActivityDescription = healthActivityDescription
        _workoutType = State(initialValue: initialWorkoutType)
        _rotationSelection = State(
            initialValue: initialWorkoutType.isEmpty || initialWorkoutType == "run"
                ? "extra"
                : initialWorkoutType
        )
        let start = initialStartedAt ?? initialCompletedAt.addingTimeInterval(-30 * 60)
        _startedAt = State(initialValue: start)
        _completedAt = State(initialValue: initialCompletedAt)
    }

    private var availableVariants: [String] {
        let values = settings?.workouts.first(where: { $0.id == workoutType })?.variants
            ?? WorkoutFormatting.variantsByWorkout[workoutType] ?? []
        return values.reduce(into: []) { unique, value in
            if !unique.contains(value) { unique.append(value) }
        }
    }

    private var availableWorkouts: [WorkoutDefinition] {
        settings?.workouts.filter(\.enabled) ?? []
    }

    private var muscleGroups: [String] {
        settings?.muscleGroups ?? WorkoutSettingsDefaults.muscleGroups
    }

    private var availableRotation: [String] {
        settings?.rotation.filter { id in
            settings?.workouts.first(where: { $0.id == id })?.enabled == true
        } ?? WorkoutFormatting.workoutTypes
    }

    private func workoutName(_ id: String) -> String {
        settings?.workouts.first(where: { $0.id == id })?.name ?? WorkoutFormatting.label(id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard
                    workoutCard
                    rotationCard

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .safeAreaInset(edge: .bottom) {
                saveButton
            }
            .navigationTitle("Log workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
            }
        }
        .environment(\.timeZone, WorkoutFormatting.sonoraTimeZone)
        .onChange(of: workoutType) { _, newValue in
            variant = ""
            rotationSelection = availableRotation.contains(newValue) && newValue != "run"
                ? newValue
                : "extra"
            musclesTrained = Set(settings?.workouts.first(where: { $0.id == newValue })?.muscles ?? [])
            customName = ""
        }
        .onChange(of: variant) { _, newValue in
            guard let definition = settings?.workouts.first(where: { $0.id == workoutType }) else { return }
            musclesTrained = Set(definition.variantMuscles[newValue] ?? definition.muscles)
        }
        .task {
            settings = try? await planService.fetchSettings()
            if let definition = settings?.workouts.first(where: { $0.id == workoutType }) {
                musclesTrained = Set(definition.muscles)
            }
        }
        .onChange(of: startedAt) { _, newValue in
            if !hasCustomEndTime {
                completedAt = newValue.addingTimeInterval(30 * 60)
            }
        }
        .onChange(of: hasCustomEndTime) { _, isCustom in
            if !isCustom {
                completedAt = startedAt.addingTimeInterval(30 * 60)
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "figure.cooldown")
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 15))

            Text("Nice work.")
                .font(.title.bold())

            Text(healthActivityDescription.map { "Apple Health · \($0)" } ?? "Log your session and your upcoming plan will adjust around it.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.82))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: [.indigo, .blue],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22)
        )
    }

    private var workoutCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardTitle("Workout details", symbol: "figure.strengthtraining.traditional")

            pickerRow("Workout") {
                Picker("Workout", selection: $workoutType) {
                    Text("Choose a workout").tag("")
                    ForEach(availableWorkouts, id: \.id) { definition in
                        Text(definition.name).tag(definition.id)
                    }
                    Text("Custom workout").tag("custom")
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            if workoutType == "custom" {
                TextField("Workout name", text: $customName)
            }

            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Muscles trained").font(.subheadline.weight(.semibold))
                ForEach(muscleGroups, id: \.self) { muscle in
                    Toggle(WorkoutFormatting.label(muscle), isOn: Binding(
                        get: { musclesTrained.contains(muscle) },
                        set: { selected in
                            if selected { musclesTrained.insert(muscle) }
                            else { musclesTrained.remove(muscle) }
                        }
                    ))
                }
            }

            if !availableVariants.isEmpty {
                Divider()

                pickerRow("Variant") {
                    Picker("Variant", selection: $variant) {
                        Text("Choose one").tag("")
                        ForEach(availableVariants, id: \.self) { option in
                            Text(WorkoutFormatting.label(option)).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }

            Divider()

            HStack {
                Label("Started", systemImage: "play.circle")
                    .foregroundStyle(.secondary)
                Spacer()
                DatePicker(
                    "Started",
                    selection: $startedAt,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .tint(.indigo)
            }

            Toggle("Choose a different end time", isOn: $hasCustomEndTime)
                .tint(.indigo)

            if hasCustomEndTime {
                HStack {
                    Label("Ended", systemImage: "stop.circle")
                        .foregroundStyle(.secondary)
                    Spacer()
                    DatePicker(
                        "Ended",
                        selection: $completedAt,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .tint(.indigo)
                }
            } else {
                Text("Ends at \(WorkoutFormatting.displayTime(completedAt)) · 30 minutes")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
    }

    private var rotationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Plan rotation", symbol: "arrow.trianglehead.2.clockwise")

            Text("Choose what this workout counts toward, or keep it extra.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Picker("Counts toward", selection: $rotationSelection) {
                Text("Extra workout").tag("extra")
                ForEach(availableRotation, id: \.self) { type in
                    Text(workoutName(type)).tag(type)
                }
            }
            .pickerStyle(.menu)
            .tint(.indigo)

            Text(rotationSelection == "extra"
                 ? "This logs the workout without advancing your rotation."
                 : "This session will fulfill \(workoutName(rotationSelection)) in your rotation.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 20))
    }

    private var saveButton: some View {
        Button {
            Task { await saveWorkout() }
        } label: {
            HStack(spacing: 10) {
                if isSaving {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                }
                Text(isSaving ? "Saving workout…" : "Save workout")
                    .font(.headline)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                LinearGradient(
                    colors: [.indigo, .blue],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 17)
            )
        }
        .disabled(isSaving || workoutType.isEmpty)
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private func cardTitle(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline)
    }

    private func pickerRow<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            content()
        }
    }

    @MainActor
    private func saveWorkout() async {
        guard !isSaving, !workoutType.isEmpty else { return }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let request = LogCompletedWorkoutRequest(
            workoutType: workoutType,
            completedAt: WorkoutFormatting.apiDate(completedAt),
            startedAt: WorkoutFormatting.apiDate(startedAt),
            variant: variant.isEmpty ? nil : variant,
            rotationType: rotationSelection == "extra" ? nil : rotationSelection,
            firstCandidateStart: WorkoutFormatting.tomorrowAtSeven(),
            calendarEvents: [],
            pushUsesRings: false,
            musclesTrained: musclesTrained.sorted(),
            customName: workoutType == "custom"
                ? customName.trimmingCharacters(in: .whitespacesAndNewlines)
                : settings?.workouts.first(where: { $0.id == workoutType })?.name
        )

        do {
            let updatedPlan = try await planService.logCompletedWorkout(request)
            onSaved(updatedPlan)
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "Could not save the workout. Check the API connection and try again."
        }
    }
}
