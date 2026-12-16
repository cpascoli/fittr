import Foundation
import SwiftData

/// Eight weeks of invented history for the recorded walkthrough: workouts,
/// weigh-ins, steps and meals. Loaded only with `--demo-data` on a UI-testing
/// launch, where the store is in memory, so it never reaches real data.
enum DemoData {
    static let weeks = 8

    static func load(in context: ModelContext, now: Date = .now) throws {
        guard try context.fetch(FetchDescriptor<WorkoutSession>()).isEmpty else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let days = weeks * 7
        var random = Generator(state: 20_261_216)

        func day(_ back: Int, hour: Int = 0, minute: Int = 0) -> Date {
            let base = calendar.date(byAdding: .day, value: -back, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base) ?? base
        }

        // Body weight: 88 kg easing down to about 84.5, weighed most mornings.
        for old in try context.fetch(FetchDescriptor<BodyWeightEntry>()) { context.delete(old) }
        var latest = 88.0
        for back in stride(from: days, through: 0, by: -1) where back == 0 || back == days || random.chance(0.8) {
            let trend = 88.0 - 3.5 * Double(days - back) / Double(days)
            latest = ((trend + random.between(-0.45, 0.45)) * 10).rounded() / 10
            context.insert(BodyWeightEntry(recordedAt: day(back, hour: 7, minute: 10), weightKg: latest))
        }
        if let profile = try context.fetch(FetchDescriptor<UserProfile>()).first {
            profile.startingWeightKg = 88
            profile.currentWeightKg = latest
            profile.targetWeightKg = 80
        }

        // Steps and active energy, as Apple Health would report them.
        for back in 0...days {
            let steps = back == 0 ? 4_200 : Int(random.between(5_500, 11_500))
            context.insert(DailyActivity(
                day: day(back),
                steps: steps,
                distanceKm: Double(steps) * 0.00075,
                activeEnergyKcal: Double(steps) * 0.045 + random.between(40, 120),
                exerciseMinutes: Double(steps) / 180
            ))
        }

        // Workouts: the plan's own days, with the odd one missed.
        let templates = try context.fetch(FetchDescriptor<WorkoutTemplate>())
        for back in stride(from: days, through: 1, by: -1) {
            let weekday = (calendar.component(.weekday, from: day(back)) + 5) % 7 + 1
            guard let template = templates.first(where: { $0.weekdayRaw == weekday && !$0.isOffPlan }),
                  [.strength, .cardio, .swimming].contains(template.type),
                  back <= 2 || random.chance(0.85) else { continue }
            let progress = Double(days - back) / Double(days)
            try addSession(template, start: day(back, hour: 18, minute: Int(random.between(0, 40))),
                           progress: progress, random: &random, in: context)
        }

        // Meals for the last ten days, and breakfast today.
        let breakfasts = [("Greek yoghurt, berries and granola", 380), ("Two eggs on toast and a flat white", 450), ("Porridge with banana and honey", 410)]
        let lunches = [("Chicken salad wrap", 520), ("Tuna poke bowl", 610), ("Lentil soup and sourdough", 480)]
        let dinners = [("Grilled salmon, rice and greens", 690), ("Prawn pad thai", 780), ("Beef stir-fry with noodles", 740)]
        let snacks = [("Apple and a handful of almonds", 210), ("Protein shake", 180)]
        func eat(_ meal: (String, Int), at date: Date) {
            let entry = FoodEntry(eatenAt: date, summary: meal.0)
            let kcal = Double(meal.1) + (random.between(-3, 3)).rounded() * 10
            FoodLog.apply(
                FoodEstimate(kcal: kcal, kcalLow: kcal - 60, kcalHigh: kcal + 70, proteinGrams: (kcal / 22).rounded(),
                             basis: "A typical serving of each item."),
                to: entry
            )
            context.insert(entry)
        }
        for back in stride(from: 10, through: 1, by: -1) {
            eat(breakfasts[back % 3], at: day(back, hour: 8, minute: 15))
            eat(lunches[(back + 1) % 3], at: day(back, hour: 13, minute: 5))
            if random.chance(0.6) { eat(snacks[back % 2], at: day(back, hour: 16, minute: 30)) }
            eat(dinners[(back + 2) % 3], at: day(back, hour: 19, minute: 45))
        }
        eat(breakfasts[1], at: day(0, hour: 8, minute: 5))

        try context.save()
    }

    private static func addSession(
        _ template: WorkoutTemplate,
        start: Date,
        progress: Double,
        random: inout Generator,
        in context: ModelContext
    ) throws {
        let session = try WorkoutSessionFactory.start(template: template, scheduled: nil, source: .scheduled, in: context)
        session.startedAt = start
        session.createdAt = start
        var clock = start
        for exercise in session.orderedExercises {
            guard let plan = exercise.prescription else { continue }
            if plan.isOptional, random.chance(0.4) {
                exercise.status = .skipped
                continue
            }
            exercise.startedAt = clock
            let base = ExerciseLibrarySeed.startingWeightKg[plan.exerciseId]
            for number in 1...max(plan.targetSets, 1) {
                let seconds = Double(plan.targetDurationSeconds ?? 45)
                let set = ExerciseSet(setNumber: number, startedAt: clock, status: .completed, exercise: exercise)
                if let base, let low = plan.minReps, let high = plan.maxReps {
                    // Two kilos up roughly every three weeks, reps drifting up in between.
                    set.weightKg = base + 2 * (progress * 3).rounded(.down)
                    let within = (progress * 3).truncatingRemainder(dividingBy: 1)
                    set.reps = min(high, low + Int(within * Double(high - low + 1)) - (number > 1 ? 1 : 0) + 1)
                    set.rir = 3
                    clock.addTimeInterval(50)
                } else {
                    set.durationSeconds = seconds
                    clock.addTimeInterval(seconds)
                }
                set.completedAt = clock
                exercise.sets.append(set)
                clock.addTimeInterval(Double(plan.targetRestSeconds))
            }
            exercise.endedAt = clock
            exercise.status = .completed
        }
        if let cardio = session.cardio {
            cardio.distanceKm = (random.between(11, 15) * 10).rounded() / 10
            cardio.machineCalories = random.between(260, 340).rounded()
            cardio.averageHeartRate = random.between(118, 131).rounded()
        }
        if let swim = session.swim {
            swim.laps = Int(random.between(28, 40))
            swim.distanceMeters = Double(swim.laps ?? 0) * swim.poolLengthMeters
            swim.swimDurationSeconds = 1_500
            swim.stroke = "Freestyle"
        }
        session.endedAt = clock
        // Past days have no slot of their own, so each session brings one:
        // the week strip and adherence then count it as done.
        let slot = ScheduledWorkout(scheduledStart: start, status: .completed, createdAt: start, template: template, completedSession: session)
        context.insert(slot)
        session.scheduled = slot
        session.sessionRPE = Int(random.between(5, 8))
        session.enjoyment = Int(random.between(3, 6))
    }

    /// A fixed sequence, so every recording shows the same numbers.
    struct Generator {
        var state: UInt64

        mutating func unit() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }

        mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
        mutating func chance(_ probability: Double) -> Bool { unit() < probability }
    }
}
