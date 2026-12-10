import SwiftUI

struct HealthKitWorkoutImportView: View {
    let planService: WorkoutPlanService
    let onSaved: ([PlannedWorkout]) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var healthStore = HealthKitWorkoutStore.shared
    @State private var isConnecting = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: healthStore.isAutoSyncEnabled ? "heart.fill" : "heart.text.square.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 74)
                    .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 22))

                Text(healthStore.isAutoSyncEnabled ? "Apple Health is connected" : "Automatic Watch sync")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text("When a workout saved by your Apple Watch reaches Apple Health, this app will send it to your planner. The match uses the workout activity and today’s scheduled session. You can correct the result in Workout History.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)

                if let errorMessage = healthStore.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }

                Button {
                    Task { await connect() }
                } label: {
                    HStack {
                        if isConnecting { ProgressView().tint(.indigo) }
                        Text(
                            isConnecting
                                ? "Connecting…"
                                : healthStore.isAutoSyncEnabled
                                    ? (healthStore.isSyncing ? "Syncing workouts…" : "Sync recent workouts")
                                    : "Enable automatic sync"
                        )
                            .font(.headline)
                    }
                    .foregroundStyle(.indigo)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                }
                .disabled(isConnecting || healthStore.isSyncing || !healthStore.isAvailable)

                if healthStore.isAutoSyncEnabled && !healthStore.isSyncing {
                    Text("Automatic sync is on. You can sync again here if the phone or API was offline.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }

                if !healthStore.isAvailable {
                    Text("Apple Health is available on iPhone, not in the simulator.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
            .navigationTitle("Apple Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } }
            }
        }
    }

    @MainActor
    private func connect() async {
        isConnecting = true
        defer { isConnecting = false }
        await healthStore.startAutomaticSync(using: planService)
        if healthStore.isAutoSyncEnabled {
            let plan = (try? await planService.fetchPlan()) ?? []
            onSaved(plan)
        }
    }
}
