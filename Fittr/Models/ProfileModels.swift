import Foundation
import SwiftData

@Model
final class UserProfile {
    @Attribute(.unique) var id: UUID
    var dateOfBirth: Date
    var heightCm: Double
    var startingWeightKg: Double
    var currentWeightKg: Double
    var targetWeightKg: Double
    /// Units for **lifting loads only** — the weight on the dumbbell, and the
    /// volume derived from it. Body weight and distances stay metric: the gym's
    /// rack labelling has nothing to do with how you think about either.
    ///
    /// Storage is always kilograms; this only affects display and entry.
    var preferredUnitsRaw: String
    /// `FormulaSex` raw value, or empty when not chosen. Only used to pick
    /// which textbook equation the resting burn is compared against.
    /// Defaulted so the store migrates; see `FittrSchema`.
    var formulaSexRaw: String = ""
    var createdAt: Date
    var updatedAt: Date

    var formulaSex: FormulaSex? {
        get { FormulaSex(rawValue: formulaSexRaw) }
        set { formulaSexRaw = newValue?.rawValue ?? "" }
    }

    /// Body mass index: weight for height. `nil` without a height.
    func bmi(atWeightKg weightKg: Double) -> Double? {
        let metres = heightCm / 100
        return metres > 0 ? weightKg / (metres * metres) : nil
    }

    var liftingUnits: UnitSystem {
        get { UnitSystem(rawValue: preferredUnitsRaw) ?? .metric }
        set { preferredUnitsRaw = newValue.rawValue }
    }

    var ageYears: Int {
        Calendar.current.dateComponents([.year], from: dateOfBirth, to: Date.now).year ?? 0
    }

    init(
        id: UUID = UUID(),
        dateOfBirth: Date,
        heightCm: Double,
        startingWeightKg: Double,
        currentWeightKg: Double,
        targetWeightKg: Double,
        liftingUnits: UnitSystem = .metric,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.dateOfBirth = dateOfBirth
        self.heightCm = heightCm
        self.startingWeightKg = startingWeightKg
        self.currentWeightKg = currentWeightKg
        self.targetWeightKg = targetWeightKg
        self.preferredUnitsRaw = liftingUnits.rawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class AppSettings {
    @Attribute(.unique) var id: UUID
    var hasCompletedOnboarding: Bool
    var weightIncrementKg: Double
    /// The heaviest dumbbell the lifter owns; 0 means no limit. Progression
    /// stops suggesting heavier dumbbells here and adds sets and reps instead.
    /// Defaulted so the store migrates; see `FittrSchema`.
    var heaviestDumbbellKg: Double = 0
    var hapticsEnabled: Bool
    var restSoundEnabled: Bool
    var workoutRemindersEnabled: Bool
    var restRemindersEnabled: Bool
    var reminderLeadMinutes: Int
    var autoPlayExerciseTrack: Bool
    var restartExerciseTrack: Bool
    var afterTrackBehaviorRaw: String
    var calendarSyncEnabled: Bool
    var calendarTwoWaySyncEnabled: Bool
    var healthWriteEnabled: Bool
    /// Pull walks, runs and daily steps in from Apple Health. Defaults carry the
    /// store across the migration; see `FittrSchema` on keeping changes additive.
    var healthImportEnabled: Bool = false
    var healthLastSyncAt: Date?
    /// Resting burn (BMR) in kcal a day at `restingReferenceWeightKg`. The
    /// starting figure is the estimate made from October to December 2026 of
    /// weigh-ins; it is editable in Settings. Defaulted so the store migrates.
    var restingKcalPerDay: Double = 1750
    /// Body weight the resting figure was set at. Resting burn is moved by
    /// about 10 kcal for each kilo of difference from it.
    var restingReferenceWeightKg: Double = 91
    /// How far below the day's burn to aim to eat.
    var targetDeficitKcal: Double = 500
    /// What to assume was eaten on a past day with nothing logged, until there
    /// are enough logged days to average instead.
    var assumedIntakeKcal: Double = 2000
    var preferredWorkoutHour: Int?
    var preferredWorkoutMinute: Int?
    var defaultPoolLengthMeters: Double
    var createdAt: Date
    var updatedAt: Date

    var afterTrackBehavior: AfterTrackBehavior {
        get { AfterTrackBehavior(rawValue: afterTrackBehaviorRaw) ?? .continueCurrent }
        set { afterTrackBehaviorRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        hasCompletedOnboarding: Bool = false,
        weightIncrementKg: Double = 2.0,
        hapticsEnabled: Bool = true,
        restSoundEnabled: Bool = false,
        workoutRemindersEnabled: Bool = false,
        restRemindersEnabled: Bool = true,
        reminderLeadMinutes: Int = 30,
        autoPlayExerciseTrack: Bool = true,
        restartExerciseTrack: Bool = true,
        afterTrackBehavior: AfterTrackBehavior = .continueCurrent,
        calendarSyncEnabled: Bool = false,
        calendarTwoWaySyncEnabled: Bool = false,
        healthWriteEnabled: Bool = false,
        healthImportEnabled: Bool = false,
        preferredWorkoutHour: Int? = nil,
        preferredWorkoutMinute: Int? = nil,
        defaultPoolLengthMeters: Double = 25,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.weightIncrementKg = weightIncrementKg
        self.hapticsEnabled = hapticsEnabled
        self.restSoundEnabled = restSoundEnabled
        self.workoutRemindersEnabled = workoutRemindersEnabled
        self.restRemindersEnabled = restRemindersEnabled
        self.reminderLeadMinutes = reminderLeadMinutes
        self.autoPlayExerciseTrack = autoPlayExerciseTrack
        self.restartExerciseTrack = restartExerciseTrack
        self.afterTrackBehaviorRaw = afterTrackBehavior.rawValue
        self.calendarSyncEnabled = calendarSyncEnabled
        self.calendarTwoWaySyncEnabled = calendarTwoWaySyncEnabled
        self.healthWriteEnabled = healthWriteEnabled
        self.healthImportEnabled = healthImportEnabled
        self.preferredWorkoutHour = preferredWorkoutHour
        self.preferredWorkoutMinute = preferredWorkoutMinute
        self.defaultPoolLengthMeters = defaultPoolLengthMeters
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class BodyWeightEntry {
    @Attribute(.unique) var id: UUID
    var recordedAt: Date
    var weightKg: Double
    var source: String
    var notes: String
    var healthKitUUID: String?

    init(
        id: UUID = UUID(),
        recordedAt: Date = .now,
        weightKg: Double,
        source: String = "manual",
        notes: String = "",
        healthKitUUID: String? = nil
    ) {
        self.id = id
        self.recordedAt = recordedAt
        self.weightKg = weightKg
        self.source = source
        self.notes = notes
        self.healthKitUUID = healthKitUUID
    }
}

@Model
final class PersonalRecord {
    @Attribute(.unique) var id: UUID
    var kindRaw: String
    var exerciseId: UUID?
    var exerciseName: String
    var achievedAt: Date
    var workoutSessionId: UUID?
    var value: Double
    var secondaryValue: Double?
    var unitLabel: String
    var notes: String

    var kind: PersonalRecordKind {
        get { PersonalRecordKind(rawValue: kindRaw) ?? .heaviestWeight }
        set { kindRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        kind: PersonalRecordKind,
        exerciseId: UUID? = nil,
        exerciseName: String,
        achievedAt: Date = .now,
        workoutSessionId: UUID? = nil,
        value: Double,
        secondaryValue: Double? = nil,
        unitLabel: String,
        notes: String = ""
    ) {
        self.id = id
        self.kindRaw = kind.rawValue
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.achievedAt = achievedAt
        self.workoutSessionId = workoutSessionId
        self.value = value
        self.secondaryValue = secondaryValue
        self.unitLabel = unitLabel
        self.notes = notes
    }
}

@Model
final class HealthMetricReference {
    @Attribute(.unique) var id: UUID
    var kind: String
    var recordedAt: Date
    var value: Double
    var unit: String
    var healthKitUUID: String?

    init(
        id: UUID = UUID(),
        kind: String,
        recordedAt: Date,
        value: Double,
        unit: String,
        healthKitUUID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.recordedAt = recordedAt
        self.value = value
        self.unit = unit
        self.healthKitUUID = healthKitUUID
    }
}

@Model
final class PlannedExerciseLoad {
    @Attribute(.unique) var id: UUID
    var exerciseId: UUID
    var weightKg: Double
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        exerciseId: UUID,
        weightKg: Double,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.exerciseId = exerciseId
        self.weightKg = weightKg
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// The two versions of the Mifflin-St Jeor equation.
enum FormulaSex: String, CaseIterable, Identifiable {
    case female
    case male

    var id: String { rawValue }
    var title: String { self == .female ? "Female" : "Male" }
}
