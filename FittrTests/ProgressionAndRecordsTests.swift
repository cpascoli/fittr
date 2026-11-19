import Foundation
import SwiftData
import Testing
@testable import Fittr

struct ProgressionAndRecordsTests {
    @Test func progressionRequiresTopOfRangeOnAllSets() {
        let sets = [
            CompletedSetSummary(setNumber: 1, weightKg: 10, reps: 12, rir: 3, status: .completed),
            CompletedSetSummary(setNumber: 2, weightKg: 10, reps: 12, rir: 3, status: .completed),
        ]
        let suggestion = ProgressionEngine.suggestion(
            exerciseId: SeedID.gobletSquat,
            exerciseName: "Goblet Squat",
            targetMinReps: 8,
            targetMaxReps: 12,
            targetSets: 2,
            completedSets: sets,
            incrementKg: 2
        )
        #expect(suggestion?.suggestedWeightKg == 12)
    }

    @Test func progressionDoesNotFireWhenRepsStayInMiddleOfRange() {
        let sets = [
            CompletedSetSummary(setNumber: 1, weightKg: 10, reps: 10, rir: 3, status: .completed),
            CompletedSetSummary(setNumber: 2, weightKg: 10, reps: 11, rir: 3, status: .completed),
        ]
        let suggestion = ProgressionEngine.suggestion(
            exerciseId: SeedID.gobletSquat,
            exerciseName: "Goblet Squat",
            targetMinReps: 8,
            targetMaxReps: 12,
            targetSets: 2,
            completedSets: sets,
            incrementKg: 2
        )
        #expect(suggestion == nil)
    }

    private func topOfRange(_ weight: Double, sets: Int, reps: Int = 12) -> [CompletedSetSummary] {
        (1...sets).map {
            CompletedSetSummary(setNumber: $0, weightKg: weight, reps: reps, rir: 3, status: .completed)
        }
    }

    private func dumbbellSuggestion(
        weight: Double,
        sets: Int,
        maxReps: Int = 12,
        heaviest: Double?,
        equipment: Equipment = .dumbbell
    ) -> ProgressionSuggestion? {
        ProgressionEngine.suggestion(
            exerciseId: SeedID.gobletSquat,
            exerciseName: "One-Arm Dumbbell Row",
            targetMinReps: 8,
            targetMaxReps: maxReps,
            targetSets: sets,
            completedSets: topOfRange(weight, sets: sets, reps: maxReps),
            incrementKg: 2,
            equipment: equipment,
            heaviestDumbbellKg: heaviest,
            templateExerciseId: UUID()
        )
    }

    @Test func belowHeaviestDumbbellStillAddsWeight() {
        let suggestion = dumbbellSuggestion(weight: 16, sets: 2, heaviest: 20)
        #expect(suggestion?.kind == .addWeight)
        #expect(suggestion?.suggestedWeightKg == 18)
    }

    @Test func heavierStepIsClampedToHeaviestDumbbell() {
        let suggestion = dumbbellSuggestion(weight: 19, sets: 2, heaviest: 20)
        #expect(suggestion?.kind == .addWeight)
        #expect(suggestion?.suggestedWeightKg == 20)
        #expect(suggestion?.incrementKg == 1)
    }

    @Test func atHeaviestDumbbellAddsASetThenRaisesReps() {
        #expect(dumbbellSuggestion(weight: 20, sets: 2, heaviest: 20)?.kind == .addSet(toSets: 3))
        #expect(dumbbellSuggestion(weight: 20, sets: 3, heaviest: 20)?.kind == .raiseReps(toMaxReps: 15))
        #expect(dumbbellSuggestion(weight: 20, sets: 3, maxReps: 15, heaviest: 20) == nil)
    }

    @Test func heaviestDumbbellOnlyLimitsDumbbells() {
        let machine = dumbbellSuggestion(weight: 40, sets: 2, heaviest: 20, equipment: .machine)
        #expect(machine?.kind == .addWeight)
        #expect(machine?.suggestedWeightKg == 42)
        let noLimit = dumbbellSuggestion(weight: 20, sets: 2, heaviest: 0)
        #expect(noLimit?.suggestedWeightKg == 22)
    }

    @Test func cueDoesNotAnnounceAHeavierDumbbellThanOwned() {
        let lift = LiftSnapshot(
            exerciseId: SeedID.gobletSquat,
            exerciseName: "Goblet Squat",
            targetSets: 2,
            maxReps: 12,
            sets: topOfRange(20, sets: 2),
            equipment: .dumbbell
        )
        let cue = SessionCueBuilder.cue(
            lifts: [lift],
            plannedWeightKg: [:],
            incrementKg: 2,
            heaviestDumbbellKg: 20,
            formatWeight: { "\(Int($0)) kg" }
        )
        #expect(cue?.readyToProgress == false)
        #expect(cue?.headline.contains("22") == false)
    }

    @Test func snapshotSurvivesTemplateChange() {
        let original = TemplateExerciseSnapshot(
            id: UUID(),
            exerciseId: SeedID.gobletSquat,
            exerciseName: "Goblet Squat",
            category: .strength,
            trackingMode: .repsWeight,
            laterality: .bilateral,
            order: 0,
            targetSets: 2,
            minReps: 8,
            maxReps: 12,
            targetDurationSeconds: nil,
            targetRestSeconds: 90,
            isOptional: false,
            equipment: .dumbbell,
            slug: "goblet-squat"
        )
        let snapshot = TemplateSnapshot(
            templateId: SeedID.mondayStrength,
            name: "Full Body Strength",
            type: .strength,
            estimatedDurationMinutes: 40,
            notes: "",
            exercises: [original]
        )
        let json = SnapshotCodec.encode(snapshot)
        let decoded = SnapshotCodec.decode(json)
        #expect(decoded?.exercises.first?.targetSets == 2)
        #expect(decoded?.exercises.first?.maxReps == 12)
    }

    @Test func movingAverageIsSevenDayWindow() {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let values = (0..<7).map { offset in
            DatedValue(date: Calendar.current.date(byAdding: .day, value: offset, to: day)!, value: Double(offset + 1))
        }
        let averages = WorkoutMath.movingAverage(values: values, windowDays: 7)
        #expect(averages.last != nil)
        #expect(averages.first?.value == 1)
    }

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ offset: Int, hour: Int = 7) -> Date {
        let base = Date(timeIntervalSince1970: 1_793_491_200) // a UTC midnight
        return base.addingTimeInterval(TimeInterval(offset * 86_400 + hour * 3_600))
    }

    @Test func dailyMovingAverageHasOneValuePerDayAndAveragesDailyMeansFirst() {
        let values = [
            DatedValue(date: day(0), value: 94),
            DatedValue(date: day(0, hour: 20), value: 96), // same day: mean 95
            DatedValue(date: day(2), value: 93),
        ]
        let averages = WorkoutMath.dailyMovingAverage(values: values, windowDays: 7, calendar: utc)
        #expect(averages.count == 3)
        #expect(averages[0].value == 95)
        #expect(averages[1].value == 95) // day 1 has no weigh-in, carries day 0
        #expect(averages[2].value == 94) // (95 + 93) / 2, not (94 + 96 + 93) / 3
    }

    @Test func dailyMovingAverageDropsWeigh_insOlderThanTheWindow() {
        let values = [
            DatedValue(date: day(0), value: 100),
            DatedValue(date: day(7), value: 90),
        ]
        let averages = WorkoutMath.dailyMovingAverage(values: values, windowDays: 7, calendar: utc)
        #expect(averages.last?.value == 90)
        #expect(averages.count == 8)
    }

    @Test func changePerDaySpreadsAGapAcrossItsDays() {
        let earlier = DatedValue(date: day(0), value: 94)
        let later = DatedValue(date: day(4), value: 93.6)
        let change = WorkoutMath.changePerDay(from: earlier, to: later, calendar: utc)
        #expect(abs((change ?? 0) - -0.1) < 0.000_1)
        let series = (0...10).map { DatedValue(date: day($0), value: 95 - Double($0) * 0.1) }
        let recent = WorkoutMath.recentChangePerDay(series, days: 7, calendar: utc)
        #expect(abs((recent ?? 0) - -0.1) < 0.000_1)
    }

    @Test func adherencePercentage() {
        #expect(WorkoutMath.weeklyAdherence(planned: 4, completed: 3) == 0.75)
        #expect(WorkoutMath.weeklyAdherence(planned: 0, completed: 1) == 0)
    }

    @Test func acceptedProgressionPrefillsNextWeight() throws {
        let container = try FittrSchema.container(inMemory: true)
        let context = ModelContext(container)
        PlannedLoadService.accept(exerciseId: SeedID.gobletSquat, weightKg: 12, in: context)
        #expect(PlannedLoadService.weight(for: SeedID.gobletSquat, in: context) == 12)
        PlannedLoadService.consume(exerciseId: SeedID.gobletSquat, in: context)
        #expect(PlannedLoadService.weight(for: SeedID.gobletSquat, in: context) == nil)
    }

    @Test @MainActor func lastSetRestsBeforeNextExerciseAndPausesMusic() throws {
        let container = try FittrSchema.container(inMemory: true)
        let context = ModelContext(container)
        let first = exerciseSnapshot(id: SeedID.gobletSquat, name: "Goblet Squat", order: 0)
        let second = exerciseSnapshot(id: SeedID.romanianDeadlift, name: "Romanian Deadlift", order: 1)
        let snapshot = TemplateSnapshot(
            templateId: SeedID.mondayStrength,
            name: "Full Body Strength",
            type: .strength,
            estimatedDurationMinutes: 40,
            notes: "",
            exercises: [first, second]
        )
        let session = WorkoutSession(
            name: snapshot.name,
            type: snapshot.type,
            source: .manual,
            templateSnapshotJSON: SnapshotCodec.encode(snapshot),
            workoutTemplateId: snapshot.templateId
        )
        session.exercises = [
            ExerciseSession(
                exerciseId: first.exerciseId,
                exerciseName: first.exerciseName,
                order: 0,
                snapshotJSON: SnapshotCodec.encodeExercise(first),
                workout: session
            ),
            ExerciseSession(
                exerciseId: second.exerciseId,
                exerciseName: second.exerciseName,
                order: 1,
                snapshotJSON: SnapshotCodec.encodeExercise(second),
                workout: session
            ),
        ]
        context.insert(session)
        try context.save()

        let music = MockMusicService()
        music.isPlaying = true
        music.nowPlaying = MusicTrackInfo(id: "1", title: "Track", artist: "Artist")
        let controller = ActiveWorkoutController(
            session: session,
            modelContext: context,
            haptics: MockHapticService(),
            notifications: MockNotificationService(),
            music: music,
            settings: nil,
            profile: nil
        )

        controller.completeSet()
        #expect(controller.isResting)
        #expect(controller.isRestingBeforeNextExercise)
        #expect(controller.currentExerciseIndex == 0)
        #expect(controller.nextExerciseName == "Romanian Deadlift")
        #expect(music.isPlaying == false)

        controller.stopMusic()
        #expect(music.nowPlaying == nil)

        controller.startNextSet()
        #expect(controller.currentExerciseIndex == 1)
        #expect(controller.currentExercise?.exerciseName == "Romanian Deadlift")
        #expect(controller.isResting == false)
    }

    @Test @MainActor func secondPrescribedSetRestsThenAdvancesInsteadOfStartingSetThree() throws {
        let container = try FittrSchema.container(inMemory: true)
        let context = ModelContext(container)
        let first = exerciseSnapshot(id: SeedID.gobletSquat, name: "Goblet Squat", order: 0, targetSets: 2)
        let second = exerciseSnapshot(id: SeedID.romanianDeadlift, name: "Romanian Deadlift", order: 1, targetSets: 2)
        let snapshot = TemplateSnapshot(
            templateId: SeedID.mondayStrength,
            name: "Full Body Strength",
            type: .strength,
            estimatedDurationMinutes: 40,
            notes: "",
            exercises: [first, second]
        )
        let session = WorkoutSession(
            name: snapshot.name,
            type: snapshot.type,
            source: .manual,
            templateSnapshotJSON: SnapshotCodec.encode(snapshot),
            workoutTemplateId: snapshot.templateId
        )
        session.exercises = [
            ExerciseSession(
                exerciseId: first.exerciseId,
                exerciseName: first.exerciseName,
                order: 0,
                snapshotJSON: SnapshotCodec.encodeExercise(first),
                workout: session
            ),
            ExerciseSession(
                exerciseId: second.exerciseId,
                exerciseName: second.exerciseName,
                order: 1,
                snapshotJSON: SnapshotCodec.encodeExercise(second),
                workout: session
            ),
        ]
        context.insert(session)
        try context.save()

        let controller = ActiveWorkoutController(
            session: session,
            modelContext: context,
            haptics: MockHapticService(),
            notifications: MockNotificationService(),
            music: MockMusicService(),
            settings: nil,
            profile: nil
        )

        controller.completeSet()
        #expect(controller.isResting)
        #expect(controller.isRestingBeforeNextExercise == false)
        #expect(controller.currentSetNumber == 2)

        controller.startNextSet()
        controller.completeSet()
        #expect(controller.isRestingBeforeNextExercise)
        #expect(controller.currentExerciseIndex == 0)
        #expect(controller.currentSetNumber == 3)

        controller.startNextSet()
        #expect(controller.currentExerciseIndex == 1)
        #expect(controller.currentExercise?.exerciseName == "Romanian Deadlift")
        #expect(controller.currentSetNumber == 1)
        #expect(controller.isResting == false)
    }

    private func exerciseSnapshot(id: UUID, name: String, order: Int, targetSets: Int = 1) -> TemplateExerciseSnapshot {
        TemplateExerciseSnapshot(
            id: UUID(),
            exerciseId: id,
            exerciseName: name,
            category: .strength,
            trackingMode: .repsWeight,
            laterality: .bilateral,
            order: order,
            targetSets: targetSets,
            minReps: 8,
            maxReps: 12,
            targetDurationSeconds: nil,
            targetRestSeconds: 90,
            isOptional: false,
            equipment: .dumbbell,
            slug: name
        )
    }
}
