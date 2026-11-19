import Foundation

struct ProgressionSuggestion: Equatable, Sendable {
    /// What to change next time. Heavier is the default; the other two only
    /// appear once the lift is already at the heaviest dumbbell available.
    enum Kind: Equatable, Sendable {
        case addWeight
        case addSet(toSets: Int)
        case raiseReps(toMaxReps: Int)
    }

    var kind: Kind = .addWeight
    /// The template slot to change for `.addSet` and `.raiseReps`.
    var templateExerciseId: UUID?
    var exerciseId: UUID
    var exerciseName: String
    var lastWeightKg: Double
    /// The sets that earned the suggestion, left as numbers so the summary can
    /// show them in the lifter's units.
    var workingSets: [CompletedSetSummary]
    var suggestedWeightKg: Double
    var incrementKg: Double
    var reason: String
}

enum ProgressionEngine {
    /// Once a dumbbell lift is at the heaviest dumbbell, sets go up to this
    /// many before the rep ceiling starts to rise.
    static let maxSetsAtHeaviest = 3
    /// The rep ceiling stops rising here. Past about 15 a set turns into an
    /// endurance test; a harder variation is the better next step.
    static let maxRepsAtHeaviest = 15

    /// Conservative: every prescribed set must reach the top of the rep range.
    /// If RIR was logged, the easiest set must still have at least 2 RIR.
    /// Suggestions never mutate stored weights.
    ///
    /// With `heaviestDumbbellKg` set, a dumbbell lift never gets a heavier
    /// weight than that. At the limit it gets another set (up to
    /// `maxSetsAtHeaviest`), then a higher rep ceiling (up to
    /// `maxRepsAtHeaviest`), and after that nothing.
    static func suggestion(
        exerciseId: UUID,
        exerciseName: String,
        targetMinReps: Int?,
        targetMaxReps: Int?,
        targetSets: Int,
        completedSets: [CompletedSetSummary],
        incrementKg: Double,
        equipment: Equipment? = nil,
        heaviestDumbbellKg: Double? = nil,
        templateExerciseId: UUID? = nil
    ) -> ProgressionSuggestion? {
        guard let targetMaxReps, targetMaxReps > 0 else { return nil }
        let working = completedSets.filter { $0.status == .completed && ($0.weightKg ?? 0) > 0 }
        guard working.count >= targetSets, !working.isEmpty else { return nil }
        guard working.allSatisfy({ ($0.reps ?? 0) >= targetMaxReps }) else { return nil }

        let rirValues = working.compactMap(\.rir)
        if !rirValues.isEmpty, (rirValues.min() ?? 0) < 2 {
            return nil
        }

        let lastWeight = working.compactMap(\.weightKg).max() ?? 0
        guard lastWeight > 0 else { return nil }
        let workingSets = working.sorted { $0.setNumber < $1.setNumber }

        let cap = equipment == .dumbbell ? heaviestDumbbellKg.flatMap { $0 > 0 ? $0 : nil } : nil
        guard let cap, lastWeight >= cap - 0.05 else {
            // Never past the rack: 19 kg plus a 2 kg step suggests 20, not 21.
            let suggested = cap.map { min(lastWeight + incrementKg, $0) } ?? lastWeight + incrementKg
            return ProgressionSuggestion(
                exerciseId: exerciseId,
                exerciseName: exerciseName,
                lastWeightKg: lastWeight,
                workingSets: workingSets,
                suggestedWeightKg: suggested,
                incrementKg: suggested - lastWeight,
                reason: "All \(targetSets) sets reached \(targetMaxReps) reps with room to spare. Consider a modest increase next time."
            )
        }

        // At the heaviest dumbbell, more work comes from volume instead of load.
        // Both changes edit the template, so they need a slot to edit.
        guard templateExerciseId != nil else { return nil }
        let kind: ProgressionSuggestion.Kind
        let reason: String
        if targetSets < maxSetsAtHeaviest {
            kind = .addSet(toSets: targetSets + 1)
            let floor = targetMinReps.map { "\($0)" } ?? "fewer"
            reason = "You're at your heaviest dumbbell. Add a set; it's fine to drop to \(floor) reps and build back up to \(targetMaxReps)."
        } else if targetMaxReps < maxRepsAtHeaviest {
            kind = .raiseReps(toMaxReps: maxRepsAtHeaviest)
            reason = "You're at your heaviest dumbbell with \(targetSets) sets. Keep adding reps, and lower each one slowly."
        } else {
            return nil
        }
        return ProgressionSuggestion(
            kind: kind,
            templateExerciseId: templateExerciseId,
            exerciseId: exerciseId,
            exerciseName: exerciseName,
            lastWeightKg: lastWeight,
            workingSets: workingSets,
            suggestedWeightKg: lastWeight,
            incrementKg: 0,
            reason: reason
        )
    }

    static func suggestions(
        from session: WorkoutSessionSummary,
        incrementKg: Double,
        heaviestDumbbellKg: Double? = nil
    ) -> [ProgressionSuggestion] {
        session.exercises.compactMap { exercise in
            ProgressionEngine.suggestion(
                exerciseId: exercise.exerciseId,
                exerciseName: exercise.exerciseName,
                targetMinReps: exercise.minReps,
                targetMaxReps: exercise.maxReps,
                targetSets: exercise.targetSets,
                completedSets: exercise.sets,
                incrementKg: incrementKg,
                equipment: exercise.equipment,
                heaviestDumbbellKg: heaviestDumbbellKg,
                templateExerciseId: exercise.templateExerciseId
            )
        }
    }
}

struct CompletedSetSummary: Equatable, Sendable {
    var setNumber: Int
    var weightKg: Double?
    var reps: Int?
    var rir: Double?
    var status: SetStatus
}

struct ExerciseSessionSummary: Equatable, Sendable {
    var exerciseId: UUID
    var exerciseName: String
    var minReps: Int?
    var maxReps: Int?
    var targetSets: Int
    var sets: [CompletedSetSummary]
    var equipment: Equipment?
    var templateExerciseId: UUID?
}

struct WorkoutSessionSummary: Equatable, Sendable {
    var exercises: [ExerciseSessionSummary]
}

extension WorkoutSession {
    var progressionSummary: WorkoutSessionSummary {
        WorkoutSessionSummary(
            exercises: orderedExercises.map { exercise in
                let prescription = exercise.prescription
                return ExerciseSessionSummary(
                    exerciseId: exercise.exerciseId,
                    exerciseName: exercise.exerciseName,
                    minReps: exercise.prescription?.minReps,
                    maxReps: exercise.prescription?.maxReps,
                    targetSets: exercise.prescription?.targetSets ?? exercise.completedSets.count,
                    sets: exercise.orderedSets.map {
                        CompletedSetSummary(
                            setNumber: $0.setNumber,
                            weightKg: $0.weightKg,
                            reps: $0.reps,
                            rir: $0.rir,
                            status: $0.status
                        )
                    },
                    equipment: prescription?.equipment,
                    templateExerciseId: prescription?.id
                )
            }
        )
    }
}
