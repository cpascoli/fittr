import Foundation

/// One finished workout's contribution to a day's burn.
struct WorkoutBurn: Equatable, Identifiable {
    var id: UUID
    var name: String
    var kcal: Double
    /// Walking-type sessions add nothing here: the phone counted their steps,
    /// and that energy is already in the day's movement figure.
    var countedInMovement: Bool
}

/// A day's energy in and out.
struct EnergyDay: Equatable {
    var day: Date
    var eatenKcal: Double
    var entryCount: Int
    var unestimatedCount: Int
    /// Nothing was logged on this past day, so `eatenKcal` is a stand-in: a
    /// usual day's intake, not a record. The day still does not count as complete.
    var intakeAssumed = false
    var restingKcal: Double
    /// Active energy from Apple Health: steps, walks and runs.
    var movementKcal: Double
    var steps: Int
    var workouts: [WorkoutBurn]
    /// Energy spent digesting what was eaten.
    var digestionKcal: Double
    var targetDeficitKcal: Double

    var workoutKcal: Double { workouts.reduce(0) { $0 + $1.kcal } }
    var burnedKcal: Double { restingKcal + movementKcal + workoutKcal + digestionKcal }
    /// Positive when less was eaten than burned.
    var deficitKcal: Double { burnedKcal - eatenKcal }
    /// How much more can be eaten and still end the day on target. Negative
    /// once the target is out of reach on what has been burned so far.
    var leftToEatKcal: Double { deficitKcal - targetDeficitKcal }
    /// A day only counts towards averages when every entry has a figure;
    /// otherwise missing calories would pass for a large deficit.
    var isComplete: Bool { entryCount > 0 && unestimatedCount == 0 }
}

struct EnergyWeek: Equatable {
    var completeDays: Int
    var averageDeficitKcal: Double?
    /// Fat loss the average deficit implies over a week.
    var impliedKgPerWeek: Double? { averageDeficitKcal.map { $0 * 7 / EnergyEngine.kcalPerKgFat } }
}

/// Works out energy in and out from what the app already records. Plain values
/// in, plain values out, so the arithmetic can be tested without a store.
enum EnergyEngine {
    static let kcalPerKgFat = 7700.0
    /// Resting burn moves by about this much for each kilo of body weight.
    static let restingKcalPerKg = 10.0
    /// Share of eaten energy spent digesting it.
    static let digestionShare = 0.10
    /// Longest a logged session is believed for. One left open overnight
    /// should not burn a day's worth of energy.
    static let longestSessionSeconds: TimeInterval = 2 * 3600

    struct Session: Equatable {
        var id: UUID
        var name: String
        var type: WorkoutType
        var fromHealth: Bool
        var startedAt: Date
        var endedAt: Date?
        /// What the treadmill or bike displayed, if it was typed in.
        var machineKcal: Double?
    }

    struct Inputs {
        var food: [(eatenAt: Date, kcal: Double?)] = []
        var activity: [(day: Date, steps: Int, activeKcal: Double)] = []
        var sessions: [Session] = []
        var weights: [(recordedAt: Date, kg: Double)] = []
        var fallbackWeightKg: Double
        var restingKcalPerDay: Double
        var restingReferenceWeightKg: Double
        var targetDeficitKcal: Double
        /// Used for unlogged past days until enough logged days exist to average.
        var assumedIntakeKcal: Double = 2000
    }

    /// How many fully logged days it takes before their average replaces the
    /// fixed assumption, and how far back to look for them.
    static let daysNeededForTypicalIntake = 3
    static let typicalIntakeWindowDays = 14

    /// A usual day's intake: the average of the fully logged days in the two
    /// weeks before `now`, or the fixed assumption while there are too few.
    static func typicalIntakeKcal(inputs: Inputs, calendar: Calendar = .current, now: Date = .now) -> (kcal: Double, fromLoggedDays: Int) {
        let today = calendar.startOfDay(for: now)
        let earliest = calendar.date(byAdding: .day, value: -typicalIntakeWindowDays, to: today) ?? today
        let byDay = Dictionary(grouping: inputs.food.filter { $0.eatenAt >= earliest && $0.eatenAt < today }) {
            calendar.startOfDay(for: $0.eatenAt)
        }
        let totals = byDay.values
            .filter { day in day.allSatisfy { $0.kcal != nil } }
            .map { day in day.reduce(0) { $0 + ($1.kcal ?? 0) } }
        guard totals.count >= daysNeededForTypicalIntake else { return (inputs.assumedIntakeKcal, 0) }
        return (totals.reduce(0, +) / Double(totals.count), totals.count)
    }

    /// Energy above resting per kilo of body weight per hour. Resting is
    /// counted once, for the whole day, so a session only adds what it costs
    /// on top of sitting still.
    static func netKcalPerKgHour(for type: WorkoutType) -> Double {
        switch type {
        case .strength: 2.5
        case .cardio: 3.0
        case .swimming: 5.0
        case .recovery, .rest, .mixed: 0
        }
    }

    static func day(_ date: Date, inputs: Inputs, calendar: Calendar = .current, now: Date = .now) -> EnergyDay {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let inDay: (Date) -> Bool = { $0 >= start && $0 < end }

        let food = inputs.food.filter { inDay($0.eatenAt) }
        // A past day with nothing logged was not a day of fasting. Showing it
        // as a deficit of the whole day's burn would be wrong by about a day's
        // food, so it gets a usual day's intake. Today is left alone: nothing
        // logged yet there means nothing eaten yet.
        let intakeAssumed = food.isEmpty && start < calendar.startOfDay(for: now)
        let eaten = intakeAssumed
            ? typicalIntakeKcal(inputs: inputs, calendar: calendar, now: now).kcal
            : food.reduce(0) { $0 + ($1.kcal ?? 0) }
        let movement = inputs.activity.first { calendar.startOfDay(for: $0.day) == start }
        let weight = weightKg(at: end, inputs: inputs)

        let workouts: [WorkoutBurn] = inputs.sessions
            .filter { !$0.fromHealth && $0.endedAt != nil && inDay($0.startedAt) }
            .sorted { $0.startedAt < $1.startedAt }
            .map { session in
                let rate = netKcalPerKgHour(for: session.type)
                let seconds = min(longestSessionSeconds, max(0, (session.endedAt ?? session.startedAt).timeIntervalSince(session.startedAt)))
                let hours = seconds / 3600
                var kcal = rate * weight * hours
                if let machine = session.machineKcal, machine > 0, rate > 0 {
                    // Machines show total energy; take off what resting would
                    // have used over the same time.
                    kcal = max(0, machine - weight * hours)
                }
                return WorkoutBurn(id: session.id, name: session.name, kcal: kcal, countedInMovement: rate == 0)
            }

        return EnergyDay(
            day: start,
            eatenKcal: eaten,
            entryCount: food.count,
            unestimatedCount: food.filter { $0.kcal == nil }.count,
            intakeAssumed: intakeAssumed,
            restingKcal: restingKcal(atWeight: weight, inputs: inputs),
            movementKcal: movement?.activeKcal ?? 0,
            steps: movement?.steps ?? 0,
            workouts: workouts,
            digestionKcal: eaten * digestionShare,
            targetDeficitKcal: inputs.targetDeficitKcal
        )
    }

    /// The seven days before `date`, averaging only the complete ones.
    static func weekBefore(_ date: Date, inputs: Inputs, calendar: Calendar = .current) -> EnergyWeek {
        let today = calendar.startOfDay(for: date)
        let days = (1...7).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
            .map { day($0, inputs: inputs, calendar: calendar, now: date) }
            .filter(\.isComplete)
        let average = days.isEmpty ? nil : days.reduce(0) { $0 + $1.deficitKcal } / Double(days.count)
        return EnergyWeek(completeDays: days.count, averageDeficitKcal: average)
    }

    /// The Mifflin-St Jeor estimate of resting burn: what a typical person of
    /// this size and age uses. A yardstick for the figure in use, not a
    /// replacement for one worked out from real weight change.
    static func mifflinStJeorKcal(weightKg: Double, heightCm: Double, ageYears: Int, sex: FormulaSex) -> Double {
        10 * weightKg + 6.25 * heightCm - 5 * Double(ageYears) + (sex == .male ? 5 : -161)
    }

    static func restingKcal(atWeight weightKg: Double, inputs: Inputs) -> Double {
        inputs.restingKcalPerDay + restingKcalPerKg * (weightKg - inputs.restingReferenceWeightKg)
    }

    /// The latest weigh-in up to `date`; before any, the earliest one.
    static func weightKg(at date: Date, inputs: Inputs) -> Double {
        let sorted = inputs.weights.sorted { $0.recordedAt < $1.recordedAt }
        return sorted.last { $0.recordedAt < date }?.kg ?? sorted.first?.kg ?? inputs.fallbackWeightKg
    }
}

extension EnergyEngine.Inputs {
    /// Gathers the engine's inputs from the stored models.
    @MainActor
    init(
        food: [FoodEntry],
        activity: [DailyActivity],
        sessions: [WorkoutSession],
        weights: [BodyWeightEntry],
        profile: UserProfile?,
        settings: AppSettings?
    ) {
        self.init(
            food: food.map { ($0.eatenAt, $0.estimatedKcal) },
            activity: activity.map { ($0.day, $0.steps, $0.activeEnergyKcal) },
            sessions: sessions.map {
                EnergyEngine.Session(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    fromHealth: $0.source == .health,
                    startedAt: $0.startedAt,
                    endedAt: $0.endedAt,
                    machineKcal: $0.cardio?.machineCalories
                )
            },
            weights: weights.map { ($0.recordedAt, $0.weightKg) },
            fallbackWeightKg: profile?.currentWeightKg ?? 0,
            restingKcalPerDay: settings?.restingKcalPerDay ?? 1750,
            restingReferenceWeightKg: settings?.restingReferenceWeightKg ?? 91,
            targetDeficitKcal: settings?.targetDeficitKcal ?? 500,
            assumedIntakeKcal: settings?.assumedIntakeKcal ?? 2000
        )
    }
}
