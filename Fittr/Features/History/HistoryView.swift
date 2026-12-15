import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \FoodEntry.eatenAt) private var food: [FoodEntry]
    private var energy = EnergyQueries()
    @Query(sort: \ExerciseDefinition.name) private var exercises: [ExerciseDefinition]

    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]

    private var units: UnitSystem { profiles.first?.liftingUnits ?? .metric }
    @State private var month = HistoryCalendar.monthStart(of: .now)
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var foodRequest: FoodEditorRequest?
    @State private var selectedExerciseID: UUID?
    @State private var sessionPendingDelete: WorkoutSession?

    var body: some View {
        let calendar = Calendar.current
        let daySessions = finished
            .filter { calendar.isDate($0.startedAt, inSameDayAs: selectedDay) }
            .sorted { $0.startedAt < $1.startedAt }
        let dayFood = food.filter { calendar.isDate($0.eatenAt, inSameDayAs: selectedDay) }

        NavigationStack {
            List {
                Section {
                    HistoryMonthGrid(
                        month: $month,
                        selectedDay: $selectedDay,
                        workoutDays: Set(finished.map { calendar.startOfDay(for: $0.startedAt) }),
                        foodDays: Set(food.map { calendar.startOfDay(for: $0.eatenAt) })
                    )
                    .listRowInsets(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))
                }

                Section {
                    NavigationLink {
                        EnergyDayView(day: selectedDay)
                    } label: {
                        energyLine
                    }
                    .accessibilityIdentifier("history.energy")
                } header: {
                    Text(dayTitle)
                        .accessibilityIdentifier("history.dayTitle")
                }

                Section("Workouts") {
                    if daySessions.isEmpty {
                        Text("No workout this day.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(daySessions, id: \.id) { session in
                        NavigationLink {
                            WorkoutDetailView(session: session)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.name)
                                    .font(.headline)
                                Text(session.startedAt.formatted(date: .omitted, time: .shortened) + " · " + summaryLine(session))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("history.row")
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Delete", role: .destructive) {
                                sessionPendingDelete = session
                            }
                        }
                    }
                }

                Section("Food") {
                    if dayFood.isEmpty {
                        Text("No food logged this day.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(dayFood, id: \.id) { entry in
                        Button {
                            foodRequest = FoodEditorRequest(entry: entry)
                        } label: {
                            FoodEntryRow(entry: entry)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("history.food")
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Delete", role: .destructive) {
                                try? FoodLog.delete(entry, in: modelContext)
                            }
                        }
                    }
                    Button {
                        foodRequest = FoodEditorRequest(start: .text, eatenAt: defaultFoodTime)
                    } label: {
                        Label(calendar.isDateInToday(selectedDay) ? "Log food" : "Add food for this day", systemImage: "plus")
                    }
                    .accessibilityIdentifier("history.addFood")
                }
            }
            .navigationTitle("History")
            .sheet(item: $foodRequest) { request in
                FoodEntryEditor(request: request)
            }
            .confirmationDialog(
                "Delete this workout?",
                isPresented: Binding(
                    get: { sessionPendingDelete != nil },
                    set: { if !$0 { sessionPendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete workout", role: .destructive) {
                    if let session = sessionPendingDelete {
                        delete(session)
                    }
                    sessionPendingDelete = nil
                }
            } message: {
                Text("It will be removed from history, records, and next-session weights as if it never happened.")
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Exercise log") {
                        ForEach(exercises, id: \.id) { exercise in
                            Button(exercise.name) { selectedExerciseID = exercise.id }
                        }
                    }
                }
            }
            .navigationDestination(item: $selectedExerciseID) { id in
                if let exercise = exercises.first(where: { $0.id == id }) {
                    ExerciseHistoryView(exercise: exercise)
                }
            }
        }
    }

    /// History is finished workouts only. An unfinished session used to appear here
    /// with a duration ticking upward, and swiping it away deleted a workout that
    /// `RootTabView` still held in `presentedSession` — reading that deleted model
    /// is a crash. Unfinished work belongs to the resume banner on Today.
    private var finished: [WorkoutSession] {
        sessions.filter { $0.endedAt != nil }
    }

    private var dayTitle: String {
        if Calendar.current.isDateInToday(selectedDay) { return "Today" }
        if Calendar.current.isDateInYesterday(selectedDay) { return "Yesterday" }
        return selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// A past day gets midday, the least wrong guess; today gets now.
    private var defaultFoodTime: Date {
        if Calendar.current.isDateInToday(selectedDay) { return .now }
        return Calendar.current.date(byAdding: .hour, value: 12, to: selectedDay) ?? selectedDay
    }

    /// The day's energy in one line, leading to the full breakdown.
    private var energyLine: some View {
        let day = EnergyEngine.day(selectedDay, inputs: energy.inputs)
        let balance = day.deficitKcal >= 0
            ? "\(EnergyFormatting.kcal(day.deficitKcal)) deficit"
            : "\(EnergyFormatting.kcal(-day.deficitKcal)) surplus"
        return VStack(alignment: .leading, spacing: 3) {
            Text("Energy: \(balance)")
                .font(.headline)
            Text(energyDetail(day))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func energyDetail(_ day: EnergyDay) -> String {
        let eaten = "\(EnergyFormatting.kcal(day.eatenKcal)) eaten\(day.intakeAssumed ? " (assumed)" : "")"
        let burned = "\(EnergyFormatting.kcal(day.burnedKcal)) burned"
        let steps = day.steps > 0 ? " · \(day.steps.formatted()) steps" : ""
        let pending = day.unestimatedCount > 0 ? " · some food has no calories yet" : ""
        return "\(eaten) · \(burned)\(steps)\(pending)"
    }

    private func delete(_ session: WorkoutSession) {
        // Only workouts Fittr wrote are Fittr's to remove from Health. An imported
        // one belongs to the app that recorded it, and would come back anyway.
        let healthUUID = session.source == .health ? nil : session.healthKitWorkoutUUID
        try? WorkoutSessionDeletionService.delete(session, in: modelContext)
        if let healthUUID {
            Task {
                try? await FittrDependencies.shared.health.deleteWorkout(uuid: healthUUID)
            }
        }
    }

    private func summaryLine(_ session: WorkoutSession) -> String {
        let duration = DurationFormatting.compact(seconds: session.elapsed())
        switch session.type {
        case .strength:
            return "\(duration) · \(session.completedSetCount) sets · \(NumberFormatting.volume(session.trainingVolumeKg, units: units))"
        case .cardio:
            let distance = session.cardio?.distanceKm.map { NumberFormatting.distanceKm($0, units: .metric) }
            return [duration, distance].compactMap { $0 }.joined(separator: " · ")
        case .swimming:
            let distance = session.swim?.distanceMeters.map { "\(Int($0)) m" }
            return [duration, distance].compactMap { $0 }.joined(separator: " · ")
        case .recovery, .rest, .mixed:
            let distance = session.cardio?.distanceKm.map { NumberFormatting.distanceKm($0, units: .metric) }
            let origin = session.source == .health ? "Apple Health" : nil
            return [duration, distance, origin].compactMap { $0 }.joined(separator: " · ")
        }
    }
}
