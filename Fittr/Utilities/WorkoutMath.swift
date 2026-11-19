import Foundation

enum WorkoutMath {
    /// Volume uses the entered load as-is for bilateral work.
    /// For unilateral work the entered weight is treated as load per side.
    static func setVolumeKg(
        weightKg: Double?,
        reps: Int?,
        leftReps: Int?,
        rightReps: Int?,
        laterality: Laterality
    ) -> Double {
        guard let weightKg else { return 0 }
        switch laterality {
        case .bilateral:
            return weightKg * Double(reps ?? 0)
        case .unilateral:
            let totalReps = Double((leftReps ?? 0) + (rightReps ?? 0))
            if totalReps > 0 {
                return weightKg * totalReps
            }
            return weightKg * Double(reps ?? 0)
        }
    }

    static func sessionVolumeKg(sets: [SetVolumeInput]) -> Double {
        sets.reduce(0) { partial, set in
            partial + setVolumeKg(
                weightKg: set.weightKg,
                reps: set.reps,
                leftReps: set.leftReps,
                rightReps: set.rightReps,
                laterality: set.laterality
            )
        }
    }

    static func duration(from start: Date?, to end: Date?, now: Date = .now) -> TimeInterval {
        guard let start else { return 0 }
        let finish = end ?? now
        return max(0, finish.timeIntervalSince(start))
    }

    static func averageRestSeconds(rests: [RestDurationInput]) -> Double? {
        let completed = rests.compactMap { rest -> TimeInterval? in
            guard let endedAt = rest.endedAt else { return nil }
            return max(0, endedAt.timeIntervalSince(rest.startedAt))
        }
        guard !completed.isEmpty else { return nil }
        return completed.reduce(0, +) / Double(completed.count)
    }

    static func totalRestSeconds(rests: [RestDurationInput], now: Date = .now) -> TimeInterval {
        rests.reduce(0) { partial, rest in
            partial + duration(from: rest.startedAt, to: rest.endedAt, now: now)
        }
    }

    /// Epley estimate: `weight × (1 + reps / 30)`.
    /// Only valid for weighted sets with 1...12 reps. Not used for plank/cardio.
    static func estimatedOneRepMaxKg(weightKg: Double, reps: Int) -> Double? {
        guard weightKg > 0, (1...12).contains(reps) else { return nil }
        return weightKg * (1 + Double(reps) / 30.0)
    }

    static func movingAverage(values: [DatedValue], windowDays: Int = 7) -> [DatedValue] {
        guard windowDays > 0, !values.isEmpty else { return [] }
        let sorted = values.sorted { $0.date < $1.date }
        return sorted.map { point in
            let start = Calendar.current.date(byAdding: .day, value: -(windowDays - 1), to: point.date) ?? point.date
            let window = sorted.filter { $0.date >= start && $0.date <= point.date }
            let average = window.map(\.value).reduce(0, +) / Double(window.count)
            return DatedValue(date: point.date, value: average)
        }
    }

    /// One value per calendar day, from the first weigh-in's day to the last:
    /// the mean of the daily means in the trailing `windowDays` days. Daily means
    /// first, so a day with two weigh-ins does not count double. A day whose
    /// window holds no weigh-in at all is left out rather than invented.
    static func dailyMovingAverage(
        values: [DatedValue],
        windowDays: Int = 7,
        calendar: Calendar = .current
    ) -> [DatedValue] {
        guard windowDays > 0, !values.isEmpty else { return [] }
        let byDay = Dictionary(grouping: values) { calendar.startOfDay(for: $0.date) }
            .mapValues { day in day.map(\.value).reduce(0, +) / Double(day.count) }
        guard let first = byDay.keys.min(), let last = byDay.keys.max() else { return [] }
        var result: [DatedValue] = []
        var day = first
        while day <= last {
            let window = (0..<windowDays).compactMap { offset in
                calendar.date(byAdding: .day, value: -offset, to: day).flatMap { byDay[$0] }
            }
            if !window.isEmpty {
                result.append(DatedValue(date: day, value: window.reduce(0, +) / Double(window.count)))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    /// Change per day between two points of a series, in the series' unit.
    static func changePerDay(from earlier: DatedValue, to later: DatedValue, calendar: Calendar = .current) -> Double? {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: earlier.date),
            to: calendar.startOfDay(for: later.date)
        ).day ?? 0
        guard days > 0 else { return nil }
        return (later.value - earlier.value) / Double(days)
    }

    /// The average daily change over the last `days` days of a series: the last
    /// point against the latest one at least that far back, or the first point
    /// when the series is shorter.
    static func recentChangePerDay(_ series: [DatedValue], days: Int = 7, calendar: Calendar = .current) -> Double? {
        guard let last = series.last,
              let cutoff = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: last.date))
        else { return nil }
        let earlier = series.last { $0.date <= cutoff } ?? series.first
        guard let earlier else { return nil }
        return changePerDay(from: earlier, to: last, calendar: calendar)
    }

    static func weeklyAdherence(planned: Int, completed: Int) -> Double {
        guard planned > 0 else { return 0 }
        return min(1, Double(completed) / Double(planned))
    }

    static func percentChange(from previous: Double, to current: Double) -> Double? {
        guard previous != 0 else { return nil }
        return ((current - previous) / previous) * 100
    }
}

struct SetVolumeInput: Sendable, Hashable {
    var weightKg: Double?
    var reps: Int?
    var leftReps: Int?
    var rightReps: Int?
    var laterality: Laterality
}

struct RestDurationInput: Sendable, Hashable {
    var startedAt: Date
    var endedAt: Date?
}

struct DatedValue: Sendable, Hashable, Identifiable {
    var id: Date { date }
    var date: Date
    var value: Double
}

extension ExerciseSet {
    var volumeInput: SetVolumeInput {
        SetVolumeInput(
            weightKg: weightKg,
            reps: reps,
            leftReps: leftReps,
            rightReps: rightReps,
            laterality: laterality
        )
    }

    var volumeKg: Double {
        WorkoutMath.setVolumeKg(
            weightKg: weightKg,
            reps: reps,
            leftReps: leftReps,
            rightReps: rightReps,
            laterality: laterality
        )
    }
}

extension RestInterval {
    var durationInput: RestDurationInput {
        RestDurationInput(startedAt: startedAt, endedAt: endedAt)
    }

    func actualDuration(now: Date = .now) -> TimeInterval {
        WorkoutMath.duration(from: startedAt, to: endedAt, now: now)
    }
}

extension WorkoutSession {
    var completedSetCount: Int {
        exercises.flatMap(\.sets).filter { $0.status == .completed }.count
    }

    var completedReps: Int {
        exercises.flatMap(\.sets).filter { $0.status == .completed }.reduce(0) { partial, set in
            if set.laterality == .unilateral {
                return partial + (set.leftReps ?? 0) + (set.rightReps ?? 0)
            }
            return partial + (set.reps ?? 0)
        }
    }

    var trainingVolumeKg: Double {
        WorkoutMath.sessionVolumeKg(
            sets: exercises.flatMap(\.sets).filter { $0.status == .completed }.map(\.volumeInput)
        )
    }

    func elapsed(now: Date = .now) -> TimeInterval {
        WorkoutMath.duration(from: startedAt, to: endedAt, now: now)
    }

    var totalRestSeconds: TimeInterval {
        WorkoutMath.totalRestSeconds(rests: exercises.flatMap(\.rests).map(\.durationInput), now: endedAt ?? .now)
    }

    var averageRestSeconds: Double? {
        WorkoutMath.averageRestSeconds(rests: exercises.flatMap(\.rests).map(\.durationInput))
    }

    var totalActiveSeconds: TimeInterval {
        max(0, elapsed() - totalRestSeconds)
    }
}
