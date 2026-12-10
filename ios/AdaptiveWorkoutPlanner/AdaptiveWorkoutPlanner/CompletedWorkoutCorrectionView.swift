import SwiftUI

struct CompletedWorkoutCorrectionView: View {
    @Environment(\.dismiss) private var dismiss

    let workout: CompletedWorkout
    let planService: WorkoutPlanService
    let onSaved: () async -> Void

    @State private var workoutType: String
    @State private var rotationSelection: String
    @State private var variant: String
    @State private var musclesTrained: Set<String>
    @State private var customName: String
    @State private var settings: PlannerSettings?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        workout: CompletedWorkout,
        planService: WorkoutPlanService,
        onSaved: @escaping () async -> Void
    ) {
        self.workout = workout
        self.planService = planService
        self.onSaved = onSaved
        _workoutType = State(initialValue: workout.workoutType)
        _rotationSelection = State(initialValue: workout.rotationType ?? "extra")
        _variant = State(initialValue: workout.variant ?? "")
        _musclesTrained = State(initialValue: Set(workout.musclesTrained ?? []))
        _customName = State(initialValue: workout.customName ?? "")
    }

    private var variants: [String] {
        let values = settings?.workouts.first(where: { $0.id == workoutType })?.variants
            ?? WorkoutFormatting.variantsByWorkout[workoutType] ?? []
        return values.reduce(into: []) { unique, value in
            if !unique.contains(value) { unique.append(value) }
        }
    }

    private var availableRotation: [String] {
        settings?.rotation.filter { id in
            settings?.workouts.first(where: { $0.id == id })?.enabled == true
        } ?? WorkoutFormatting.workoutTypes
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Workout") {
                    Picker("Type", selection: $workoutType) {
                        ForEach(settings?.workouts.map(\.id) ?? WorkoutFormatting.workoutTypes, id: \.self) { type in
                            Text(settings?.workouts.first(where: { $0.id == type })?.name ?? WorkoutFormatting.label(type)).tag(type)
                        }
                    }
                    if workoutType == "custom" || workout.customName != nil {
                        TextField("Workout name", text: $customName)
                    }
                    if !variants.isEmpty {
                        Picker("Variant", selection: $variant) {
                            Text("No variant").tag("")
                            ForEach(variants, id: \.self) { item in
                                Text(WorkoutFormatting.label(item)).tag(item)
                            }
                        }
                    }
                }

                Section("Plan rotation") {
                    Picker("Counts toward", selection: $rotationSelection) {
                        Text("Extra workout").tag("extra")
                        ForEach(availableRotation, id: \.self) { type in
                            Text(settings?.workouts.first(where: { $0.id == type })?.name ?? WorkoutFormatting.label(type)).tag(type)
                        }
                    }
                }

                Section("Muscles trained") {
                    ForEach(settings?.muscleGroups ?? WorkoutSettingsDefaults.muscleGroups, id: \.self) { muscle in
                        Toggle(WorkoutFormatting.label(muscle), isOn: Binding(
                            get: { musclesTrained.contains(muscle) },
                            set: { isSelected in
                                if isSelected { musclesTrained.insert(muscle) }
                                else { musclesTrained.remove(muscle) }
                            }
                        ))
                    }
                }

                if let source = workout.sourceActivity {
                    Section("Apple Health match") { Text(source).foregroundStyle(.secondary) }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Correct workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(isSaving)
                }
            }
            .onChange(of: workoutType) { _, newValue in
                variant = ""
                rotationSelection = availableRotation.contains(newValue) && newValue != "run"
                    ? newValue
                    : "extra"
                if let definition = settings?.workouts.first(where: { $0.id == newValue }) {
                    musclesTrained = Set(definition.muscles)
                    customName = definition.name
                }
            }
            .onChange(of: variant) { _, newValue in
                guard let definition = settings?.workouts.first(where: { $0.id == workoutType }) else { return }
                musclesTrained = Set(definition.variantMuscles[newValue] ?? definition.muscles)
            }
            .task { settings = try? await planService.fetchSettings() }
        }
    }

    @MainActor
    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        let request = CorrectCompletedWorkoutRequest(
            workoutType: workoutType,
            variant: variant.isEmpty ? nil : variant,
            rotationType: rotationSelection == "extra" ? nil : rotationSelection,
            musclesTrained: musclesTrained.sorted(),
            customName: customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customName
        )
        do {
            guard let recordID = workout.recordID else { return }
            _ = try await planService.correctCompletedWorkout(id: recordID, correction: request)
            await onSaved()
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "Could not save the correction."
        }
    }
}
