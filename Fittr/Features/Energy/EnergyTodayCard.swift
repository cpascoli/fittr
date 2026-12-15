import SwiftData
import SwiftUI

enum EnergyFormatting {
    /// Rounded to the nearest ten: every figure here is an estimate, and a
    /// last digit would claim a precision none of them has.
    static func kcal(_ value: Double) -> String {
        (Int((value / 10).rounded()) * 10).formatted()
    }

    static func entryKcal(_ entry: FoodEntry) -> String? {
        guard let kcal = entry.estimatedKcal else { return nil }
        if let low = entry.kcalLow, let high = entry.kcalHigh, high > low {
            return "≈ \(self.kcal(kcal)) kcal (\(self.kcal(low))–\(self.kcal(high)))"
        }
        return "\(self.kcal(kcal)) kcal"
    }
}

/// Everything the energy screens read, queried once per screen.
@MainActor
struct EnergyQueries: DynamicProperty {
    @Query(sort: \FoodEntry.eatenAt) var food: [FoodEntry]
    @Query(sort: \DailyActivity.day) var activity: [DailyActivity]
    @Query(sort: \WorkoutSession.startedAt) var sessions: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.recordedAt) var weights: [BodyWeightEntry]
    @Query(sort: \UserProfile.createdAt) var profiles: [UserProfile]
    @Query(sort: \AppSettings.createdAt) var settings: [AppSettings]

    var inputs: EnergyEngine.Inputs {
        EnergyEngine.Inputs(
            food: food,
            activity: activity,
            sessions: sessions,
            weights: weights,
            profile: profiles.first,
            settings: settings.first
        )
    }
}

/// The one number that matters during the day: how much can still be eaten
/// and leave the day on target.
struct EnergyTodayCard: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    private var data = EnergyQueries()

    private var estimation: FoodEstimationService { FittrDependencies.shared.foodEstimation }

    var body: some View {
        let today = EnergyEngine.day(.now, inputs: data.inputs)
        let budget = max(0, today.burnedKcal - today.targetDeficitKcal)
        let left = today.leftToEatKcal

        NavigationLink {
            EnergyDayView()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(text: "Energy today")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(EnergyFormatting.kcal(abs(left)))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(left >= 0 ? Color.primary : FittrTheme.warning)
                        .accessibilityIdentifier("energy.left")
                    Text(left >= 0 ? "kcal left to eat" : "kcal over target")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: min(today.eatenKcal, budget), total: max(budget, 1))
                    .tint(left >= 0 ? FittrTheme.accent : FittrTheme.warning)
                    .accessibilityHidden(true)
                HStack(spacing: 12) {
                    EnergyStat(value: EnergyFormatting.kcal(today.eatenKcal), label: "Eaten")
                    EnergyStat(value: EnergyFormatting.kcal(today.burnedKcal), label: "Burn, full day")
                    EnergyStat(value: "−\(EnergyFormatting.kcal(today.targetDeficitKcal))", label: "Target")
                }
                if today.unestimatedCount > 0 {
                    Label(pendingText(today.unestimatedCount), systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(FittrTheme.warning)
                }
            }
            .fittrCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.energy")
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            // Bring today's steps up to date, and estimate anything logged
            // while offline or before a key was set.
            await HealthActivitySyncService.sync(in: modelContext)
            await estimation.estimateMissing(in: modelContext)
        }
    }

    private func pendingText(_ count: Int) -> String {
        let entries = count == 1 ? "1 entry has" : "\(count) entries have"
        if !estimation.isConfigured { return "\(entries) no calories. Add a Claude API key in Settings." }
        if !estimation.inFlight.isEmpty { return "Estimating \(count == 1 ? "1 entry" : "\(count) entries")…" }
        return "\(entries) no calories yet, so eaten is too low."
    }
}

struct EnergyStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
