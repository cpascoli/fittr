import SwiftUI

struct RestTimerView: View {
    @Bindable var controller: ActiveWorkoutController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(controller.restIsReady ? "READY" : "REST")
                .font(.caption.weight(.bold))
                .foregroundStyle(controller.restIsReady ? FittrTheme.success : FittrTheme.restAccent)
            if controller.isRestingBeforeNextExercise, let next = controller.nextExerciseName {
                VStack(alignment: .leading, spacing: 8) {
                    Text("NEXT EXERCISE")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(next)
                        .font(.largeTitle.weight(.bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("workout.nextExercise")
                    if let plan = controller.nextExercisePlan {
                        loadPlan(plan)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(DurationFormatting.countdown(seconds: controller.remainingRest))
                .font(.system(size: 72, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(controller.restIsReady ? FittrTheme.success : FittrTheme.restAccent)
                .accessibilityIdentifier("workout.restTimer")
            ProgressView(value: controller.restProgress)
                .tint(controller.restIsReady ? FittrTheme.success : FittrTheme.restAccent)
            if let rest = controller.openRest {
                Text("Actual rest so far: \(DurationFormatting.compact(seconds: rest.actualDuration(now: controller.tick)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .fittrCard()
    }

    /// The load belongs here rather than only on the set logger: by the time the
    /// logger appears the walk to the rack has already happened.
    @ViewBuilder
    private func loadPlan(_ plan: NextExercisePlan) -> some View {
        if let weight = plan.weightKg {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(NumberFormatting.weight(weight, units: controller.units))
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                Text("= \(NumberFormatting.alternateWeight(weight, units: controller.units))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if plan.isPerSide {
                    Text("each side")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workout.nextWeight")
        }
        if let reps = repsLine(plan) {
            Text(reps)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .accessibilityIdentifier("workout.nextReps")
        }
        if let detail = detailLine(plan) {
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("workout.nextTarget")
        }
    }

    private func repsLine(_ plan: NextExercisePlan) -> String? {
        guard let reps = plan.reps else { return nil }
        if plan.isPerSide, let right = plan.rightReps, right != reps {
            return "\(reps) left · \(right) right reps"
        }
        return plan.isPerSide ? "\(reps) reps each side" : "\(reps) reps"
    }

    private func detailLine(_ plan: NextExercisePlan) -> String? {
        let parts = [plan.targetLabel, plan.equipmentLabel, plan.basis?.label].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
