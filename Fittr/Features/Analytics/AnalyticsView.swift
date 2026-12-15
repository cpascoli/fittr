import Charts
import SwiftData
import SwiftUI

struct AnalyticsView: View {
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.recordedAt) private var weights: [BodyWeightEntry]
    @Query(sort: \ScheduledWorkout.scheduledStart) private var scheduled: [ScheduledWorkout]
    @Query(sort: \PersonalRecord.achievedAt, order: .reverse) private var records: [PersonalRecord]
    @Query(sort: \UserProfile.createdAt) private var profiles: [UserProfile]
    @Query(sort: \DailyActivity.day) private var activity: [DailyActivity]
    @State private var range: AnalyticsRange = .fourWeeks
    @State private var weightRange: BodyWeightChartRange = .threeMonths
    @State private var weightMode: BodyWeightChartMode = .weighIns
    /// Compact height is an iPhone on its side.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var selectedExerciseId: UUID?

    var body: some View {
        NavigationStack {
            if verticalSizeClass == .compact {
                landscapeBodyWeight
            } else {
                portrait
            }
        }
        // This is the one screen that turns. Everything else stays upright,
        // including a workout started while the phone happens to be sideways.
        .onAppear { InterfaceOrientation.allowLandscape(true) }
        .onDisappear { InterfaceOrientation.allowLandscape(false) }
    }

    /// The body-weight chart with the whole screen to itself: the range and
    /// mode controls on one row, one line of reading, and the rest is chart.
    private var landscapeBodyWeight: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                weightRangePicker
                Picker("Chart", selection: $weightMode) {
                    ForEach(BodyWeightChartMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)
            }
            BodyWeightChart(
                entries: weights,
                rangeStart: weightRange.startDate,
                targetKg: profiles.first?.targetWeightKg,
                mode: $weightMode,
                fillsHeight: true
            )
        }
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background(FittrTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .tabBar, .navigationBar)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .accessibilityIdentifier("bodyWeight.landscape")
    }

    private var weightRangePicker: some View {
        Picker("Weight range", selection: $weightRange) {
            ForEach(BodyWeightChartRange.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }

    private var portrait: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Range", selection: $range) {
                        ForEach(AnalyticsRange.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    bodySection
                    strengthSection
                    cardioSection
                    activitySection
                    adherenceSection
                    recordsSection
                }
                .padding(20)
            }
            .background(FittrTheme.backgroundGradient.ignoresSafeArea())
            .navigationTitle("Analytics")
    }

    private var filteredSessions: [WorkoutSession] {
        sessions.filter { session in
            guard session.endedAt != nil else { return false }
            if let start = range.startDate {
                return session.startedAt >= start
            }
            return true
        }
    }

    private var strengthSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Strength")
            let strength = filteredSessions.filter { $0.type == .strength }
            MetricTile(title: "Weekly volume", value: NumberFormatting.volume(currentWeeklyVolume, units: units))
            chart("Training volume", points: volumePoints(strength), format: { NumberFormatting.volume($0, units: units) })
            chart(
                "Sets / week",
                points: weeklyCount(strength, value: { Double($0.completedSetCount) }),
                format: { "\(Int($0.rounded())) sets" },
                style: .bar
            )
            if let exerciseId = selectedExerciseId ?? strengthExercises.first?.id {
                Picker("Exercise", selection: Binding(
                    get: { selectedExerciseId ?? exerciseId },
                    set: { selectedExerciseId = $0 }
                )) {
                    ForEach(strengthExercises, id: \.id) { exercise in
                        Text(exercise.name).tag(exercise.id)
                    }
                }
                chart("Weight over time", points: weightPoints(for: exerciseId), format: { NumberFormatting.weight($0, units: units) })
                chart("Estimated 1RM", points: epleyPoints(for: exerciseId), format: { NumberFormatting.weight($0, units: units) })
                Text("Estimated 1RM uses Epley: weight × (1 + reps / 30), only for 1–12 reps. It is an estimate.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var cardioSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Cardio & swim")
            let cardio = filteredSessions.filter { $0.type == .cardio || $0.type == .swimming }
            if cardio.isEmpty {
                EmptyHint(text: "No cardio or swim sessions in this range", systemImage: "figure.pool.swim")
                    .fittrCard(.subtle)
            } else {
                chart(
                    "Minutes / week",
                    points: weeklyCount(cardio, value: { $0.elapsed() / 60 }),
                    format: { "\(Int($0.rounded())) min" },
                    style: .bar
                )
                chart("Distance", points: cardio.compactMap { session in
                    let km = session.cardio?.distanceKm ?? ((session.swim?.distanceMeters ?? 0) / 1000)
                    guard km > 0 else { return nil }
                    return ChartPoint(date: session.startedAt, value: km)
                }, format: { String(format: "%.1f km", $0) })
            }
        }
    }

    /// Steps and distance Health counted, by week. Walks that were never logged
    /// as a workout show up here, which is the point of importing them.
    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Daily activity")
            let days = activity.filter { day in
                guard let start = range.startDate else { return true }
                return day.day >= start
            }
            if days.isEmpty {
                EmptyHint(text: "No step data yet. Turn on the Health import in Settings.", systemImage: "figure.walk")
                    .fittrCard(.subtle)
            } else {
                let byWeek = Dictionary(grouping: days) { DateHelpers.isoWeekStart(for: $0.day) }
                let weeks = byWeek.keys.sorted()
                chart(
                    "Steps / week",
                    points: weeks.map { week in
                        ChartPoint(date: week, value: Double((byWeek[week] ?? []).reduce(0) { $0 + $1.steps }))
                    },
                    format: { Int($0.rounded()).formatted() },
                    style: .bar
                )
                chart(
                    "Walking distance / week",
                    points: weeks.map { week in
                        ChartPoint(date: week, value: (byWeek[week] ?? []).reduce(0) { $0 + $1.distanceKm })
                    },
                    format: { String(format: "%.1f km", $0) },
                    style: .bar
                )
                let average = Double(days.reduce(0) { $0 + $1.steps }) / Double(days.count)
                Text("Average \(Int(average.rounded()).formatted()) steps a day over \(days.count) days.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Body")
            weightRangePicker
            BodyWeightChart(
                entries: weights,
                rangeStart: weightRange.startDate,
                targetKg: profiles.first?.targetWeightKg,
                mode: $weightMode
            )
            let series = filteredWeights
            if !series.isEmpty {
                if let profile = profiles.first, let latest = series.last {
                    Text("Change from start: \(NumberFormatting.signedWeight(latest.weightKg - profile.startingWeightKg, units: .metric))")
                    Text("Target \(NumberFormatting.weight(profile.targetWeightKg, units: .metric)) is a personal target, not a predicted date.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .fittrCard()
    }

    private var adherenceSection: some View {
        let stats = AnalyticsEngine.adherence(planned: scheduled.filter { $0.template?.isOptionalDay == false })
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Adherence")
                Text("Planned \(stats.planned) · Completed \(stats.completed) · Skipped \(stats.skipped)")
                Text("\(Int((stats.percent * 100).rounded()))% completion")
                    .font(.title3.weight(.semibold))
            }
            .fittrCard()
            chart("Completed each week", points: weeklyAdherencePoints(), format: { "\(Int($0.rounded()))%" }, style: .bar)
        }
    }

    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Personal records")
            if records.isEmpty {
                EmptyHint(text: "PRs appear after meaningful bests, not every session", systemImage: "trophy")
            } else {
                ForEach(records.prefix(8), id: \.id) { record in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.exerciseName)
                                .font(.headline)
                            Text(record.kind.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(record.achievedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 8)
                        Text(RecordFormatting.detail(record, units: units))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(FittrTheme.accent)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .fittrCard()
    }

    private var units: UnitSystem { profiles.first?.liftingUnits ?? .metric }


    private var strengthExercises: [ExerciseDefinition] {
        let ids = Set(filteredSessions.flatMap(\.exercises).map(\.exerciseId))
        // Reconstruct lightweight identities from sessions if needed.
        return filteredSessions
            .flatMap(\.orderedExercises)
            .reduce(into: [UUID: ExerciseDefinitionStub]()) { partial, exercise in
                partial[exercise.exerciseId] = ExerciseDefinitionStub(id: exercise.exerciseId, name: exercise.exerciseName)
            }
            .values
            .sorted { $0.name < $1.name }
            .map { stub in
                // The picker only needs id + name; fetch from first matching definition if present.
                ExerciseDefinition(
                    id: stub.id,
                    name: stub.name,
                    slug: stub.name.lowercased(),
                    category: .strength,
                    primaryMuscleGroups: [],
                    equipment: .none,
                    setupInstructions: "",
                    movementInstructions: "",
                    breathingCue: "",
                    coachingCues: [],
                    commonMistakes: []
                )
            }
            .filter { ids.contains($0.id) }
    }

    private var currentWeeklyVolume: Double {
        let start = DateHelpers.isoWeekStart(for: .now)
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? .now
        return AnalyticsEngine.weeklyVolume(sessions: sessions, in: DateInterval(start: start, end: end))
    }

    private var filteredWeights: [BodyWeightEntry] {
        weights.filter { entry in
            if let start = weightRange.startDate {
                return entry.recordedAt >= start
            }
            return true
        }
    }

    private func volumePoints(_ sessions: [WorkoutSession]) -> [ChartPoint] {
        sessions.map { ChartPoint(date: $0.startedAt, value: $0.trainingVolumeKg) }
    }

    private func weeklyCount(_ sessions: [WorkoutSession], value: (WorkoutSession) -> Double) -> [ChartPoint] {
        let grouped = Dictionary(grouping: sessions) { DateHelpers.isoWeekStart(for: $0.startedAt) }
        return grouped.keys.sorted().map { week in
            ChartPoint(date: week, value: (grouped[week] ?? []).reduce(0) { $0 + value($1) })
        }
    }

    private func weightPoints(for exerciseId: UUID) -> [ChartPoint] {
        filteredSessions.compactMap { session in
            let sets = session.orderedExercises.first { $0.exerciseId == exerciseId }?.completedSets ?? []
            guard let weight = sets.compactMap(\.weightKg).max() else { return nil }
            return ChartPoint(date: session.startedAt, value: weight)
        }
    }

    private func epleyPoints(for exerciseId: UUID) -> [ChartPoint] {
        filteredSessions.compactMap { session in
            let sets = session.orderedExercises.first { $0.exerciseId == exerciseId }?.completedSets ?? []
            let estimates = sets.compactMap { set -> Double? in
                guard let weight = set.weightKg, let reps = set.reps else { return nil }
                return WorkoutMath.estimatedOneRepMaxKg(weightKg: weight, reps: reps)
            }
            guard let best = estimates.max() else { return nil }
            return ChartPoint(date: session.startedAt, value: best)
        }
    }

    private func weeklyAdherencePoints() -> [ChartPoint] {
        let relevant = scheduled.filter { item in
            guard item.template?.isOptionalDay == false, item.template?.type.isTrainable == true else { return false }
            guard item.scheduledStart <= .now else { return false }
            if let start = range.startDate, item.scheduledStart < start { return false }
            return true
        }
        let grouped = Dictionary(grouping: relevant) { DateHelpers.isoWeekStart(for: $0.scheduledStart) }
        return grouped.keys.sorted().map { week in
            let items = grouped[week] ?? []
            let done = items.filter { $0.status == .completed }.count
            let percent = items.isEmpty ? 0 : (Double(done) / Double(items.count)) * 100
            return ChartPoint(date: week, value: percent)
        }
    }

    private func chart(
        _ title: String,
        points: [ChartPoint],
        format: @escaping (Double) -> String,
        style: TrendChart.Style = .line
    ) -> some View {
        TrendChart(title: title, points: points, format: format, style: style)
    }
}

/// A chart with the latest value and how far it has moved, so a curve is readable
/// without tracing it back to the axis.
private struct TrendChart: View {
    let title: String
    let points: [ChartPoint]
    let format: (Double) -> String
    var style: Style = .line

    enum Style {
        case line
        case bar
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer(minLength: 8)
                if let last = points.last {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(format(last.value))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        if let delta {
                            Text(delta.text)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(delta.rose ? FittrTheme.success : FittrTheme.warning)
                        }
                    }
                }
            }
            if points.isEmpty {
                EmptyHint(text: "Not enough data yet")
            } else {
                chart
                    .frame(height: 168)
            }
        }
        .fittrCard()
    }

    @ViewBuilder
    private var chart: some View {
        switch style {
        case .line:
            Chart(points) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    y: .value(title, point.value)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [FittrTheme.accent.opacity(0.32), FittrTheme.accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)
                LineMark(
                    x: .value("Date", point.date),
                    y: .value(title, point.value)
                )
                .foregroundStyle(FittrTheme.accent)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
                if point.id == points.last?.id {
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value(title, point.value)
                    )
                    .foregroundStyle(FittrTheme.accent)
                    .symbolSize(60)
                }
            }
            .chartXAxis { axis }
            .chartYAxis { yAxis }
            .chartLegend(.hidden)
            .chartPlotStyle { $0.clipped() }
        case .bar:
            Chart(points) { point in
                BarMark(
                    x: .value("Date", point.date),
                    y: .value(title, point.value)
                )
                .foregroundStyle(FittrTheme.accent.gradient)
                .cornerRadius(4)
            }
            .chartXAxis { axis }
            .chartYAxis { yAxis }
            .chartLegend(.hidden)
        }
    }

    private var axis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
            AxisGridLine().foregroundStyle(FittrTheme.hairline)
            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                .foregroundStyle(.secondary)
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
            AxisGridLine().foregroundStyle(FittrTheme.hairline)
            AxisValueLabel().foregroundStyle(.secondary)
        }
    }

    private var delta: (text: String, rose: Bool)? {
        guard points.count >= 2, let first = points.first?.value, let last = points.last?.value else { return nil }
        let change = last - first
        guard abs(change) >= 0.05 else { return nil }
        let magnitude = format(abs(change))
        if change > 0 {
            return ("+\(magnitude)", true)
        }
        return ("−\(magnitude)", false)
    }
}

private struct ExerciseDefinitionStub {
    var id: UUID
    var name: String
}
