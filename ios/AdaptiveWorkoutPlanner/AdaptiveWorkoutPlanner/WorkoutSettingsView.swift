import SwiftUI

struct WorkoutSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let planService: WorkoutPlanService
    let onPlanUpdated: ([PlannedWorkout]) -> Void

    @State private var settings = WorkoutSettingsDefaults.value
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var savedMessage: String?
    @FocusState private var isSettingsFieldFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Rotation order") {
                    ForEach(settings.rotation.indices, id: \.self) { index in
                        HStack {
                            Text(name(for: settings.rotation[index]))
                            Spacer()
                            Button { moveRotation(index, by: -1) } label: { Image(systemName: "arrow.up") }
                                .disabled(index == 0)
                            Button { moveRotation(index, by: 1) } label: { Image(systemName: "arrow.down") }
                                .disabled(index == settings.rotation.count - 1)
                        }
                    }
                }

                Section("Workout definitions") {
                    ForEach(settings.workouts.indices, id: \.self) { index in
                        DisclosureGroup(settings.workouts[index].name) {
                            TextField("Name", text: $settings.workouts[index].name)
                                .focused($isSettingsFieldFocused)
                            TextField(
                                "Variants, separated by commas",
                                text: Binding(
                                    get: { settings.workouts[index].variants.joined(separator: ", ") },
                                    set: { value in
                                        settings.workouts[index].variants = value
                                            .split(separator: ",")
                                            .map { $0.trimmingCharacters(in: .whitespaces) }
                                            .filter { !$0.isEmpty }
                                    }
                                )
                            )
                                .focused($isSettingsFieldFocused)
                            ForEach(uniqueVariants(for: index), id: \.self) { variant in
                                DisclosureGroup("\(WorkoutFormatting.label(variant)) settings") {
                                    Toggle("Uses rings", isOn: variantRingsBinding(workoutIndex: index, variant: variant))
                                    ForEach(settings.muscleGroups, id: \.self) { muscle in
                                        Toggle(
                                            WorkoutFormatting.label(muscle),
                                            isOn: variantMuscleBinding(
                                                workoutIndex: index,
                                                variant: variant,
                                                muscle: muscle
                                            )
                                        )
                                    }
                                }
                            }
                            Picker("Category", selection: $settings.workouts[index].category) {
                                Text("Cardio").tag("cardio")
                                Text("Strength").tag("strength")
                                Text("Other").tag("other")
                            }
                            if settings.workouts[index].variants.isEmpty {
                                Toggle("Uses rings", isOn: $settings.workouts[index].usesRings)
                            }
                            Toggle("HIIT morning limit", isOn: $settings.workouts[index].isHIIT)
                            Toggle("Include in rotation", isOn: $settings.workouts[index].enabled)
                            ForEach(settings.muscleGroups, id: \.self) { muscle in
                                Toggle(
                                    WorkoutFormatting.label(muscle),
                                    isOn: muscleBinding(workoutIndex: index, muscle: muscle)
                                )
                            }
                            if settings.workouts[index].id.hasPrefix("custom_") {
                                Button("Remove workout", role: .destructive) {
                                    removeWorkout(at: index)
                                }
                            }
                        }
                    }
                    Button {
                        addWorkout()
                    } label: {
                        Label("Add a workout", systemImage: "plus.circle.fill")
                    }
                }

                Section("Time constraints") {
                    timeField("Earliest start", value: $settings.timing.earliestStart)
                    timeField("Latest start", value: $settings.timing.latestStart)
                    timeField("Evening start", value: $settings.timing.eveningStart)
                    timeField("Ring morning limit", value: $settings.timing.latestRingMorningStart)
                    timeField("Other morning limit", value: $settings.timing.latestNonRingMorningStart)
                    timeField("Latest HIIT start", value: $settings.timing.latestHiitStart)
                    Stepper("Workout length: \(settings.timing.workoutDurationMinutes) min", value: $settings.timing.workoutDurationMinutes, in: 15...240, step: 15)
                    Stepper("Calendar buffer: \(settings.timing.calendarBufferMinutes) min", value: $settings.timing.calendarBufferMinutes, in: 0...240, step: 15)
                    Stepper("Max consecutive days: \(settings.timing.maxConsecutiveWorkoutDays)", value: $settings.timing.maxConsecutiveWorkoutDays, in: 1...10)
                    Stepper("Muscle recovery: \(settings.timing.muscleRecoveryDays) days", value: $settings.timing.muscleRecoveryDays, in: 0...14)
                    Toggle("Prefer runs on Sundays", isOn: $settings.timing.preferSundayRuns)
                }

                if let savedMessage { Text(savedMessage).foregroundStyle(.green) }
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            }
            .overlay {
                if isLoading { ProgressView("Loading your setup…") }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Hide keyboard") { isSettingsFieldFocused = false }
                }
            }
            .navigationTitle("Workout settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(isSaving || isLoading)
                }
            }
            .task { await load() }
        }
    }

    private func timeField(_ title: String, value: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("HH:mm", text: value)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
                .textInputAutocapitalization(.never)
                .focused($isSettingsFieldFocused)
        }
    }

    private func name(for id: String) -> String {
        settings.workouts.first(where: { $0.id == id })?.name ?? WorkoutFormatting.label(id)
    }

    private func variantRingsBinding(workoutIndex: Int, variant: String) -> Binding<Bool> {
        Binding(
            get: {
                settings.workouts[workoutIndex].variantUsesRings[variant]
                    ?? settings.workouts[workoutIndex].usesRings
            },
            set: { selected in
                settings.workouts[workoutIndex].variantUsesRings[variant] = selected
            }
        )
    }

    private func uniqueVariants(for workoutIndex: Int) -> [String] {
        settings.workouts[workoutIndex].variants.reduce(into: []) { unique, variant in
            if !unique.contains(variant) { unique.append(variant) }
        }
    }

    private func variantMuscleBinding(workoutIndex: Int, variant: String, muscle: String) -> Binding<Bool> {
        Binding(
            get: {
                (settings.workouts[workoutIndex].variantMuscles[variant]
                    ?? settings.workouts[workoutIndex].muscles).contains(muscle)
            },
            set: { selected in
                var muscles = settings.workouts[workoutIndex].variantMuscles[variant]
                    ?? settings.workouts[workoutIndex].muscles
                if selected {
                    if !muscles.contains(muscle) { muscles.append(muscle) }
                } else {
                    muscles.removeAll { $0 == muscle }
                }
                settings.workouts[workoutIndex].variantMuscles[variant] = muscles
            }
        )
    }

    private func muscleBinding(workoutIndex: Int, muscle: String) -> Binding<Bool> {
        Binding(
            get: { settings.workouts[workoutIndex].muscles.contains(muscle) },
            set: { selected in
                if selected {
                    if !settings.workouts[workoutIndex].muscles.contains(muscle) {
                        settings.workouts[workoutIndex].muscles.append(muscle)
                    }
                } else {
                    settings.workouts[workoutIndex].muscles.removeAll { $0 == muscle }
                }
            }
        )
    }

    private func moveRotation(_ index: Int, by offset: Int) {
        let target = index + offset
        guard settings.rotation.indices.contains(target) else { return }
        settings.rotation.swapAt(index, target)
    }

    private func addWorkout() {
        let suffix = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(24))
        let id = "custom_\(suffix)"
        settings.workouts.append(WorkoutDefinition(
            id: id, name: "New workout", category: "other", variants: [],
            muscles: [], usesRings: false, enabled: true
        ))
        settings.rotation.append(id)
    }

    private func removeWorkout(at index: Int) {
        let id = settings.workouts[index].id
        settings.workouts.remove(at: index)
        settings.rotation.removeAll { $0 == id }
    }

    @MainActor
    private func load() async {
        defer { isLoading = false }
        do {
            settings = try await planService.fetchSettings()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "Could not load settings."
        }
    }

    @MainActor
    private func save() async {
        isSaving = true
        errorMessage = nil
        savedMessage = nil
        defer { isSaving = false }
        do {
            settings = try await planService.saveSettings(settings)
            if let refreshedSettings = try? await planService.fetchSettings() {
                settings = refreshedSettings
            }
            let updatedPlan = try await planService.rebuildPlan()
            onPlanUpdated(updatedPlan)
            savedMessage = "Saved for both apps."
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "Could not save settings."
        }
    }
}
