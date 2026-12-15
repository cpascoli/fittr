import Foundation
import SwiftData
import Testing
@testable import Fittr

/// Swapping one day's workout for another changes that day only.
struct ScheduleReplacementTests {
    private func seededContext() throws -> ModelContext {
        let context = ModelContext(try FittrSchema.container(inMemory: true))
        try SeedService.seedIfNeeded(in: context)
        return context
    }

    /// The first upcoming workout that is not a rest day, whichever day the
    /// tests happen to run on.
    private func nextTrainable(in context: ModelContext) throws -> ScheduledWorkout {
        let items = try context.fetch(FetchDescriptor<ScheduledWorkout>(sortBy: [SortDescriptor(\.scheduledStart)]))
        return try #require(items.first { $0.status == .upcoming && $0.template?.type.isTrainable == true })
    }

    private func items(onDayOf item: ScheduledWorkout, in context: ModelContext) throws -> [ScheduledWorkout] {
        try ScheduleService.items(on: item.scheduledStart, in: context)
    }

    @Test func swappingChangesOnlyThatDayAndIsNotUndoneByTheBackfill() throws {
        let context = try seededContext()
        let item = try nextTrainable(in: context)
        let planned = try #require(item.template)
        let other = try #require(try ScheduleService.replacementChoices(for: item, in: context).first)

        try ScheduleService.replace(item, with: other, in: context)
        try ScheduleService.ensureUpcomingSchedule(in: context)

        #expect(item.template?.id == other.id)
        #expect(item.replacedTemplateId == planned.id)
        // The planned workout was not put back beside its replacement.
        #expect(try items(onDayOf: item, in: context).count == 1)
        // The same weekday next week is still what the plan says.
        let nextWeek = try #require(Calendar.current.date(byAdding: .day, value: 7, to: item.scheduledStart))
        #expect(try ScheduleService.items(on: nextWeek, in: context).map { $0.template?.id } == [planned.id])
        #expect(planned.weekday == ISOWeekday.from(date: item.scheduledStart, calendar: .current))
    }

    @Test func swappingBackRestoresThePlan() throws {
        let context = try seededContext()
        let item = try nextTrainable(in: context)
        let planned = try #require(item.template)
        let choices = try ScheduleService.replacementChoices(for: item, in: context)
        try ScheduleService.replace(item, with: try #require(choices.first), in: context)

        // A second swap keeps remembering the plan, not the first replacement.
        let afterFirst = try ScheduleService.replacementChoices(for: item, in: context)
        #expect(afterFirst.first?.id == planned.id)
        let another = try #require(afterFirst.dropFirst().first)
        try ScheduleService.replace(item, with: another, in: context)
        #expect(item.replacedTemplateId == planned.id)

        try ScheduleService.replace(item, with: planned, in: context)
        #expect(item.template?.id == planned.id)
        #expect(item.replacedTemplateId == nil)
        try ScheduleService.ensureUpcomingSchedule(in: context)
        #expect(try items(onDayOf: item, in: context).count == 1)
    }

    @Test func choicesAreOtherWorkoutsOnceEachAndNeverRest() throws {
        let context = try seededContext()
        let item = try nextTrainable(in: context)

        let choices = try ScheduleService.replacementChoices(for: item, in: context)

        #expect(!choices.isEmpty)
        #expect(Set(choices.map(\.name)).count == choices.count)
        #expect(!choices.contains { $0.name == item.template?.name })
        #expect(choices.allSatisfy { $0.type.isTrainable })
    }

    @Test func aWalkIsOfferedAndNeverScheduledByThePlan() throws {
        let context = try seededContext()
        let item = try nextTrainable(in: context)
        let before = try context.fetch(FetchDescriptor<ScheduledWorkout>()).count

        let walk = try #require(try ScheduleService.replacementChoices(for: item, in: context).last)
        #expect(walk.name == "Walk")
        #expect(walk.orderedExercises.first?.exercise?.id == SeedID.walking)
        try ScheduleService.replace(item, with: walk, in: context)
        try ScheduleService.ensureUpcomingSchedule(in: context)

        #expect(item.template?.id == SeedID.walkSwap)
        let all = try context.fetch(FetchDescriptor<ScheduledWorkout>())
        #expect(all.count == before)
        #expect(all.filter { $0.template?.id == SeedID.walkSwap }.count == 1)
        // Asking again reuses the same walk and no longer offers it for this day.
        let again = try ScheduleService.replacementChoices(for: item, in: context)
        #expect(!again.contains { $0.name == "Walk" })
        #expect(try context.fetch(FetchDescriptor<WorkoutTemplate>()).filter(\.isOffPlan).count == 1)
    }

    @Test func aCompletedWorkoutIsNotSwapped() throws {
        let context = try seededContext()
        let item = try nextTrainable(in: context)
        let planned = try #require(item.template)
        let other = try #require(try ScheduleService.replacementChoices(for: item, in: context).first)
        item.status = .completed

        try ScheduleService.replace(item, with: other, in: context)

        #expect(item.template?.id == planned.id)
    }
}
