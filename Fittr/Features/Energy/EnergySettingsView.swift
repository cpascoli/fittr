import SwiftData
import SwiftUI

/// The key that lets Claude estimate calories, and what to assume on days
/// with nothing logged. The person's own numbers are on the profile.
struct EnergySettingsView: View {
    @Bindable var settings: AppSettings
    @Environment(\.modelContext) private var modelContext
    @Query private var food: [FoodEntry]
    @State private var keyDraft = ""
    @State private var hasKey = KeychainStore.claudeAPIKey != nil

    private var estimation: FoodEstimationService { FittrDependencies.shared.foodEstimation }
    private var missing: Int { food.filter { $0.estimatedKcal == nil }.count }

    var body: some View {
        Form {
            Section {
                if hasKey {
                    LabeledContent("Claude API key", value: "Saved")
                    Button("Remove key", role: .destructive) {
                        KeychainStore.claudeAPIKey = nil
                        hasKey = false
                    }
                } else {
                    SecureField("Claude API key (sk-ant-…)", text: $keyDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("energy.apiKey")
                    Button("Save key") {
                        KeychainStore.claudeAPIKey = keyDraft
                        keyDraft = ""
                        hasKey = KeychainStore.claudeAPIKey != nil
                        Task { await estimation.estimateMissing(in: modelContext, retrying: true) }
                    }
                    .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if hasKey, missing > 0 {
                    Button(estimation.inFlight.isEmpty ? "Estimate \(missing) \(missing == 1 ? "entry" : "entries") without calories" : "Estimating…") {
                        Task { await estimation.estimateMissing(in: modelContext, retrying: true) }
                    }
                    .disabled(!estimation.inFlight.isEmpty)
                }
                if let error = estimation.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(FittrTheme.danger)
                }
            } header: {
                Text("Calorie estimates")
            } footer: {
                Text("With a key, each food entry's photo and description are sent to Anthropic's Claude API to estimate its calories. Nothing else leaves the phone. Create a key at console.anthropic.com; it is kept in this iPhone's Keychain, not in backups. Without one, type calories on each entry yourself.")
            }

            Section {
                Stepper(
                    "Unlogged days \(Int(settings.assumedIntakeKcal)) kcal",
                    value: $settings.assumedIntakeKcal,
                    in: 1000...4000,
                    step: 50
                )
            } header: {
                Text("Unlogged days")
            } footer: {
                Text("A past day with no food logged is shown with an assumed intake, not as a day of eating nothing: this figure at first, then your own average once three days in the last two weeks are fully logged. Resting burn and the target deficit are on your profile.")
            }
        }
        .navigationTitle("Energy and calories")
        .onDisappear {
            settings.updatedAt = .now
            try? modelContext.save()
        }
    }
}
