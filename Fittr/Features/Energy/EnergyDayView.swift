import SwiftData
import SwiftUI

/// One day's energy laid out: what was eaten, what was burned and from where,
/// and how the balance sits against the target. Steps back through earlier days.
struct EnergyDayView: View {
    @Environment(\.modelContext) private var modelContext
    private var data = EnergyQueries()
    @State private var day: Date
    @State private var request: FoodEditorRequest?

    init(day: Date = .now) {
        _day = State(initialValue: Calendar.current.startOfDay(for: day))
    }

    private var estimation: FoodEstimationService { FittrDependencies.shared.foodEstimation }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        let inputs = data.inputs
        let energy = EnergyEngine.day(day, inputs: inputs)
        let entries = data.food.filter { Calendar.current.isDate($0.eatenAt, inSameDayAs: day) }

        List {
            Section {
                balance(energy)
            }

            Section {
                if entries.isEmpty {
                    Text(isToday ? "Nothing logged yet today." : assumedIntakeText(inputs))
                        .foregroundStyle(.secondary)
                }
                ForEach(entries, id: \.id) { entry in
                    Button {
                        request = FoodEditorRequest(entry: entry)
                    } label: {
                        foodRow(entry)
                    }
                    .buttonStyle(.plain)
                }
                if energy.unestimatedCount > 0 {
                    pending(energy.unestimatedCount)
                }
            } header: {
sectionHeader(energy.intakeAssumed ? "Eaten, assumed" : "Eaten", energy.eatenKcal)
            }

            Section {
                line("Resting", energy.restingKcal, detail: "What your body uses at rest over the whole day")
                line(
                    "Steps and walking",
                    energy.movementKcal,
                    detail: energy.steps > 0 ? "\(energy.steps.formatted()) steps, from Apple Health" : "Nothing from Apple Health yet"
                )
                ForEach(energy.workouts) { workout in
                    line(
                        workout.name,
                        workout.kcal,
                        detail: workout.countedInMovement ? "Counted in steps and walking" : "Above resting, for the time logged"
                    )
                }
                line("Digesting food", energy.digestionKcal, detail: "About a tenth of what was eaten")
            } header: {
                sectionHeader(isToday ? "Burn, full day" : "Burned", energy.burnedKcal)
            } footer: {
                if isToday {
                    Text("Resting is counted for the whole day; movement and workouts are what has happened so far.")
                }
            }

            if isToday {
                Section("Last 7 days") {
                    week(EnergyEngine.weekBefore(.now, inputs: inputs))
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    shift(-1)
                } label: {
                    Label("Previous day", systemImage: "chevron.left")
                }
                .accessibilityIdentifier("energy.previousDay")
                Button {
                    shift(1)
                } label: {
                    Label("Next day", systemImage: "chevron.right")
                }
                .disabled(isToday)
            }
        }
        .sheet(item: $request) { request in
            FoodEntryEditor(request: request)
        }
    }

    private var title: String {
        if isToday { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func shift(_ days: Int) {
        guard let moved = Calendar.current.date(byAdding: .day, value: days, to: day), moved <= .now else { return }
        day = moved
    }

    @ViewBuilder
    private func balance(_ energy: EnergyDay) -> some View {
        let onTarget = energy.deficitKcal >= energy.targetDeficitKcal
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(EnergyFormatting.kcal(abs(energy.deficitKcal)))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(energy.intakeAssumed ? Color.secondary : onTarget ? FittrTheme.success : FittrTheme.warning)
                Text(energy.deficitKcal >= 0 ? "kcal deficit" : "kcal surplus")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            Text(balanceLine(energy, onTarget: onTarget))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func balanceLine(_ energy: EnergyDay, onTarget: Bool) -> String {
        let target = "Target \(EnergyFormatting.kcal(energy.targetDeficitKcal))."
        if energy.unestimatedCount > 0 { return "\(target) Not final: some food has no calories yet." }
        if energy.intakeAssumed { return "\(target) Nothing was logged, so this uses an assumed intake and is a rough guide only." }
        if energy.entryCount == 0 { return "\(target) Nothing eaten yet." }
        if isToday {
            return energy.leftToEatKcal >= 0
                ? "\(target) You can eat \(EnergyFormatting.kcal(energy.leftToEatKcal)) more and stay on it."
                : "\(target) \(EnergyFormatting.kcal(-energy.leftToEatKcal)) over; a one-hour walk adds about 250."
        }
        return onTarget ? "\(target) On track." : "\(target) \(EnergyFormatting.kcal(-energy.leftToEatKcal)) short of it."
    }

    private func assumedIntakeText(_ inputs: EnergyEngine.Inputs) -> String {
        let typical = EnergyEngine.typicalIntakeKcal(inputs: inputs)
        let source = typical.fromLoggedDays > 0
            ? "your average over \(typical.fromLoggedDays) fully logged days"
            : "the figure set in Settings"
        return "Nothing was logged. Assumed \(EnergyFormatting.kcal(typical.kcal)) kcal, \(source)."
    }

    private func sectionHeader(_ title: String, _ kcal: Double) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(EnergyFormatting.kcal(kcal)) kcal")
                .monospacedDigit()
        }
    }

    private func line(_ title: String, _ kcal: Double, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(EnergyFormatting.kcal(kcal))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func foodRow(_ entry: FoodEntry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.summary.isEmpty ? "Photo only" : entry.summary)
                    .multilineTextAlignment(.leading)
                Text(entry.eatenAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if estimation.inFlight.contains(entry.id) {
                ProgressView()
            } else if let kcal = entry.estimatedKcal {
                Text(EnergyFormatting.kcal(kcal))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text("—")
                    .foregroundStyle(FittrTheme.warning)
                    .accessibilityLabel("No calories yet")
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func pending(_ count: Int) -> some View {
        if estimation.isConfigured {
            Button(estimation.inFlight.isEmpty ? "Estimate \(count == 1 ? "the missing entry" : "\(count) missing entries")" : "Estimating…") {
                Task { await estimation.estimateMissing(in: modelContext, retrying: true) }
            }
            .disabled(!estimation.inFlight.isEmpty)
            if let error = estimation.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(FittrTheme.danger)
            }
        } else {
            Text("Add a Claude API key in Settings › Energy and calories, or open an entry and type its calories.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func week(_ week: EnergyWeek) -> some View {
        if let average = week.averageDeficitKcal, let kg = week.impliedKgPerWeek {
            LabeledContent(
                average >= 0 ? "Average deficit" : "Average surplus",
                value: "\(EnergyFormatting.kcal(abs(average))) kcal a day"
            )
            LabeledContent(
                average >= 0 ? "Implied loss" : "Implied gain",
                value: String(format: "%.2f kg a week", abs(kg))
            )
            Text("From \(week.completeDays) of 7 days with every entry estimated.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text("No complete days yet. A day counts once it has food logged and every entry has calories.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
