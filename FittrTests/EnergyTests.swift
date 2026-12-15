import Foundation
import SwiftData
import Testing
@testable import Fittr

/// The energy balance is arithmetic over things the app already records. These
/// pin down what counts, what is left out, and what stops a day from counting.
struct EnergyEngineTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        return calendar
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func inputs() -> EnergyEngine.Inputs {
        EnergyEngine.Inputs(
            weights: [(at(1, 8), 91)],
            fallbackWeightKg: 91,
            restingKcalPerDay: 1750,
            restingReferenceWeightKg: 91,
            targetDeficitKcal: 500
        )
    }

    @Test func aDayAddsRestingMovementWorkoutsAndDigestion() {
        var inputs = inputs()
        inputs.food = [(at(14, 9), 500), (at(14, 19), 1000), (at(13, 20), 900)]
        inputs.activity = [(at(14, 0), 6000, 250)]
        inputs.sessions = [
            .init(id: UUID(), name: "Full Body Strength", type: .strength, fromHealth: false, startedAt: at(14, 13), endedAt: at(14, 14)),
        ]

        let day = EnergyEngine.day(at(14, 12), inputs: inputs, calendar: calendar, now: at(14, 12))

        #expect(day.eatenKcal == 1500)
        #expect(day.restingKcal == 1750)
        #expect(day.movementKcal == 250)
        #expect(day.steps == 6000)
        #expect(day.workoutKcal == 2.5 * 91)
        #expect(day.digestionKcal == 150)
        let expectedBurn: Double = 2377.5
        #expect(day.burnedKcal == expectedBurn)
        #expect(day.deficitKcal == 877.5)
        #expect(day.leftToEatKcal == 377.5)
        #expect(day.isComplete)
    }

    @Test func anEntryWithoutCaloriesMakesTheDayIncomplete() {
        var inputs = inputs()
        inputs.food = [(at(14, 9), 500), (at(14, 19), nil)]

        let day = EnergyEngine.day(at(14, 12), inputs: inputs, calendar: calendar, now: at(14, 12))

        #expect(day.eatenKcal == 500)
        #expect(day.unestimatedCount == 1)
        #expect(!day.isComplete)
        // A day with nothing logged is not a day of fasting either.
        #expect(!EnergyEngine.day(at(12, 12), inputs: inputs, calendar: calendar, now: at(14, 12)).isComplete)
    }

    @Test func aPastDayWithNothingLoggedAssumesAUsualIntake() {
        var inputs = inputs()
        inputs.assumedIntakeKcal = 2000
        inputs.food = [(at(13, 12), 2400), (at(12, 12), 1800)]

        let unlogged = EnergyEngine.day(at(10, 12), inputs: inputs, calendar: calendar, now: at(14, 12))
        #expect(unlogged.intakeAssumed)
        #expect(unlogged.eatenKcal == 2000)
        #expect(unlogged.digestionKcal == 200)
        #expect(unlogged.deficitKcal == -50)
        #expect(!unlogged.isComplete)

        // Today with nothing logged yet is simply nothing eaten yet.
        let today = EnergyEngine.day(at(14, 12), inputs: inputs, calendar: calendar, now: at(14, 12))
        #expect(!today.intakeAssumed)
        #expect(today.eatenKcal == 0)

        // A logged day is never replaced, even one missing a figure.
        inputs.food.append((at(9, 12), nil))
        #expect(!EnergyEngine.day(at(9, 12), inputs: inputs, calendar: calendar, now: at(14, 12)).intakeAssumed)
    }

    @Test func threeFullyLoggedDaysReplaceTheFixedAssumption() {
        var inputs = inputs()
        inputs.food = [(at(13, 9), 400), (at(13, 19), 2000), (at(12, 12), 1800), (at(11, 12), nil)]
        #expect(EnergyEngine.typicalIntakeKcal(inputs: inputs, calendar: calendar, now: at(14, 12)).kcal == 2000)

        // A third complete day tips it over; today and incomplete days never count.
        inputs.food += [(at(10, 12), 2100), (at(14, 9), 9000)]
        let typical = EnergyEngine.typicalIntakeKcal(inputs: inputs, calendar: calendar, now: at(14, 12))
        #expect(typical.kcal == 2100)
        #expect(typical.fromLoggedDays == 3)
        #expect(EnergyEngine.day(at(8, 12), inputs: inputs, calendar: calendar, now: at(14, 12)).eatenKcal == 2100)
    }

    @Test func theTextbookFormulaAndBMI() {
        #expect(EnergyEngine.mifflinStJeorKcal(weightKg: 91, heightCm: 183, ageYears: 51, sex: .male) == 1803.75)
        #expect(EnergyEngine.mifflinStJeorKcal(weightKg: 91, heightCm: 183, ageYears: 51, sex: .female) == 1637.75)
        let profile = UserProfile(dateOfBirth: .now, heightCm: 183, startingWeightKg: 97, currentWeightKg: 91, targetWeightKg: 82)
        #expect(abs((profile.bmi(atWeightKg: 82) ?? 0) - 24.49) < 0.01)
        #expect(profile.formulaSex == nil)
    }

    @Test func restingFollowsBodyWeight() {
        var inputs = inputs()
        inputs.weights = [(at(1, 8), 91), (at(10, 8), 86)]

        #expect(EnergyEngine.day(at(5, 12), inputs: inputs, calendar: calendar, now: at(14, 12)).restingKcal == 1750)
        #expect(EnergyEngine.day(at(12, 12), inputs: inputs, calendar: calendar, now: at(14, 12)).restingKcal == 1700)
    }

    /// Health already holds the energy of a walk it recorded, and of the steps
    /// taken during a recovery session, so neither is added a second time.
    @Test func walksAreNotCountedTwice() {
        var inputs = inputs()
        inputs.activity = [(at(14, 0), 9000, 370)]
        inputs.sessions = [
            .init(id: UUID(), name: "Walk", type: .recovery, fromHealth: true, startedAt: at(14, 8), endedAt: at(14, 9)),
            .init(id: UUID(), name: "Recovery", type: .recovery, fromHealth: false, startedAt: at(14, 17), endedAt: at(14, 18)),
        ]

        let day = EnergyEngine.day(at(14, 12), inputs: inputs, calendar: calendar, now: at(14, 12))

        #expect(day.workoutKcal == 0)
        #expect(day.workouts.map(\.name) == ["Recovery"])
        #expect(day.workouts.first?.countedInMovement == true)
        #expect(day.burnedKcal == 1750 + 370)
    }

    @Test func aTreadmillReadoutReplacesTheGenericRateAndLosesItsRestingShare() {
        var inputs = inputs()
        inputs.sessions = [
            .init(id: UUID(), name: "Easy Cardio", type: .cardio, fromHealth: false, startedAt: at(14, 12), endedAt: at(14, 12, 30), machineKcal: 300),
        ]

        let day = EnergyEngine.day(at(14, 12), inputs: inputs, calendar: calendar, now: at(14, 12))

        #expect(day.workoutKcal == 300 - 91 * 0.5)
    }

    @Test func unfinishedAndRunawaySessionsAreKeptInCheck() {
        var inputs = inputs()
        inputs.sessions = [
            .init(id: UUID(), name: "Open", type: .strength, fromHealth: false, startedAt: at(14, 9), endedAt: nil),
            .init(id: UUID(), name: "Left running", type: .strength, fromHealth: false, startedAt: at(14, 13), endedAt: at(15, 12)),
        ]

        let day = EnergyEngine.day(at(14, 12), inputs: inputs, calendar: calendar, now: at(14, 12))

        #expect(day.workouts.map(\.name) == ["Left running"])
        #expect(day.workoutKcal == 2.5 * 91 * 2)
    }

    @Test func theWeekAveragesOnlyCompleteDays() {
        var inputs = inputs()
        // 2,000 eaten against 1,750 resting + 200 digestion: a 50 surplus.
        inputs.food = [(at(13, 12), 2000), (at(12, 12), 1000), (at(11, 12), nil), (at(14, 9), 5000)]

        let week = EnergyEngine.weekBefore(at(14, 12), inputs: inputs, calendar: calendar)

        #expect(week.completeDays == 2)
        // Day 13: 1,950 − 2,000 = −50. Day 12: 1,850 − 1,000 = 850.
        #expect(week.averageDeficitKcal == 400)
        #expect(week.impliedKgPerWeek == 400.0 * 7 / 7700)
        #expect(EnergyEngine.weekBefore(at(5, 12), inputs: inputs, calendar: calendar).averageDeficitKcal == nil)
    }
}

/// The request Claude is sent and how its answers are read, without a network.
struct FoodEstimatorTests {
    @Test func theRequestCarriesThePhotoTheTextAndTheSchema() throws {
        let request = try ClaudeFoodEstimator.urlRequest(
            for: FoodEstimateRequest(summary: "Pad thai", notes: "ate half", photoJPEG: Data([0xFF, 0xD8])),
            apiKey: "sk-test"
        )

        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        let body = try Self.body(of: request)
        #expect(body["model"] as? String == "claude-opus-5-5")
        #expect(body["temperature"] == nil)
        let messages = try #require(body["messages"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["image", "text"])
        let source = try #require(content[0]["source"] as? [String: String])
        #expect(source["media_type"] == "image/jpeg")
        #expect(source["data"] == Data([0xFF, 0xD8]).base64EncodedString())
        #expect((content[1]["text"] as? String)?.contains("Notes: ate half") == true)
        let format = try #require((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
    }

    private static func body(of request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [String: Any])
    }

    @Test func aTextOnlyEntrySaysThereIsNoPhoto() throws {
        let request = try ClaudeFoodEstimator.urlRequest(
            for: FoodEstimateRequest(summary: "Cappuccino", notes: "", photoJPEG: nil),
            apiKey: "sk-test"
        )
        let body = try Self.body(of: request)
        let content = try #require((body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])

        #expect(content.count == 1)
        #expect((content[0]["text"] as? String)?.contains("no photo") == true)
    }

    @Test func anAnswerIsReadPastTheThinkingBlock() throws {
        let response = #"""
        {"stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},
        {"type":"text","text":"{\"kcal\":820,\"kcal_low\":900,\"kcal_high\":950,\"protein_g\":28,\"basis\":\" One restaurant plate. \"}"}]}
        """#

        let estimate = try ClaudeFoodEstimator.parse(Data(response.utf8), status: 200)

        #expect(estimate.kcal == 820)
        // A range that does not contain its own estimate is widened to.
        #expect(estimate.kcalLow == 820)
        #expect(estimate.kcalHigh == 950)
        #expect(estimate.proteinGrams == 28)
        #expect(estimate.basis == "One restaurant plate.")
    }

    @Test func failuresAreToldApart() {
        func error(_ body: String, _ status: Int) -> FoodEstimateError? {
            do {
                _ = try ClaudeFoodEstimator.parse(Data(body.utf8), status: status)
                return nil
            } catch {
                return error as? FoodEstimateError
            }
        }
        let apiError = #"{"type":"error","error":{"type":"x","message":"Overloaded"}}"#

        #expect(error(apiError, 401) == .invalidKey)
        #expect(error(apiError, 429) == .rateLimited)
        #expect(error(apiError, 529) == .server(status: 529, message: "Overloaded"))
        #expect(error(#"{"stop_reason":"refusal","content":[]}"#, 200) == .declined)
        #expect(error(#"{"stop_reason":"max_tokens","content":[{"type":"text","text":"{\"kcal\":"}]}"#, 200) == .unreadable)
    }
}

/// When an estimate is kept, dropped or left for Claude.
@MainActor
struct FoodEstimationTests {
    private struct Stub: FoodEstimating {
        var isConfigured = true
        var result: Result<FoodEstimate, FoodEstimateError> = .success(
            FoodEstimate(kcal: 640, kcalLow: 520, kcalHigh: 780, proteinGrams: 22, basis: "One plate.")
        )
        func estimate(_ request: FoodEstimateRequest) async throws -> FoodEstimate { try result.get() }
    }

    private func makeContext() throws -> ModelContext {
        ModelContext(try FittrSchema.container(inMemory: true))
    }

    @Test func aNewEntryIsEstimatedAndTheFigureStored() async throws {
        let context = try makeContext()
        let service = FoodEstimationService(estimator: Stub())
        let entry = try FoodLog.add(FoodLog.Draft(summary: "Pad kaprao"), in: context)

        await service.estimate(entry, in: context)

        #expect(entry.estimatedKcal == 640)
        #expect(entry.kcalLow == 520)
        #expect(entry.kcalHigh == 780)
        #expect(entry.proteinGrams == 22)
        #expect(entry.estimateSource == .claude)
        #expect(service.inFlight.isEmpty)
    }

    @Test func aTypedFigureIsNeverOverwritten() async throws {
        let context = try makeContext()
        let service = FoodEstimationService(estimator: Stub())
        let entry = try FoodLog.add(FoodLog.Draft(summary: "Protein shake", manualKcal: 160), in: context)

        await service.estimate(entry, in: context)
        await service.estimateMissing(in: context)

        #expect(entry.estimatedKcal == 160)
        #expect(entry.estimateSource == .manual)
        #expect(entry.kcalLow == nil)
    }

    @Test func changingWhatWasEatenDropsTheOldEstimateButATimeChangeKeepsIt() async throws {
        let context = try makeContext()
        let service = FoodEstimationService(estimator: Stub())
        let entry = try FoodLog.add(FoodLog.Draft(summary: "Croissant"), in: context)
        await service.estimate(entry, in: context)

        try FoodLog.update(entry, with: FoodLog.Draft(eatenAt: .now.addingTimeInterval(-3600), summary: "Croissant"), in: context)
        #expect(entry.estimatedKcal == 640)

        try FoodLog.update(entry, with: FoodLog.Draft(summary: "Two croissants"), in: context)
        #expect(entry.estimatedKcal == nil)
        #expect(entry.estimateSource == nil)

        // Clearing a typed figure hands the entry back to Claude.
        try FoodLog.update(entry, with: FoodLog.Draft(summary: "Two croissants", manualKcal: 540), in: context)
        try FoodLog.update(entry, with: FoodLog.Draft(summary: "Two croissants"), in: context)
        #expect(entry.estimatedKcal == nil)
    }

    @Test func aFailureIsReportedAndNotRetriedUntilAsked() async throws {
        let context = try makeContext()
        let service = FoodEstimationService(estimator: Stub(result: .failure(.rateLimited)))
        let entry = try FoodLog.add(FoodLog.Draft(summary: "Tom yum"), in: context)

        await service.estimateMissing(in: context)
        #expect(entry.estimatedKcal == nil)
        #expect(service.lastError == FoodEstimateError.rateLimited.errorDescription)

        service.estimator = Stub()
        await service.estimateMissing(in: context)
        #expect(entry.estimatedKcal == nil)

        await service.estimateMissing(in: context, retrying: true)
        #expect(entry.estimatedKcal == 640)
        #expect(service.lastError == nil)
    }

    @Test func withoutAKeyNothingIsAttempted() async throws {
        let context = try makeContext()
        let service = FoodEstimationService(estimator: Stub(isConfigured: false))
        let entry = try FoodLog.add(FoodLog.Draft(summary: "Smoothie"), in: context)

        await service.estimate(entry, in: context)

        #expect(entry.estimatedKcal == nil)
        #expect(service.lastError == nil)
    }
}

/// The weight chart's date labels follow how much time it covers.
@MainActor
struct BodyWeightAxisTests {
    private let locale = Locale(identifier: "en_GB")

    private func labels(spanDays: Double) -> String {
        let end = Date(timeIntervalSince1970: 1_797_000_000)
        let points = [
            DatedValue(date: end.addingTimeInterval(-spanDays * 86_400), value: 95),
            DatedValue(date: end, value: 91),
        ]
        var format = BodyWeightChart.axisDateFormat(for: points)
        format.locale = locale
        format.timeZone = TimeZone(identifier: "UTC")!
        return end.formatted(format)
    }

    @Test func monthsShowTheDayAndYearsShowTheYear() {
        #expect(labels(spanDays: 90) == "11 Dec")
        #expect(labels(spanDays: 365) == "Dec 2026")
        #expect(labels(spanDays: 3000) == "Dec 2026")
    }
}

/// The g/day figure beside the weight covers the time frame on screen.
@MainActor
struct BodyWeightRangeRateTests {
    private func day(_ offset: Int) -> Date {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_797_000_000)).addingTimeInterval(Double(offset) * 86_400)
    }

    @Test func theRateRunsFromTheStartOfTheRangeToTheLatestAverage() throws {
        let average = [
            DatedValue(date: day(-90), value: 97),
            DatedValue(date: day(-30), value: 93),
            DatedValue(date: day(0), value: 91.5),
        ]

        let month = try #require(BodyWeightChart.rangeRate(of: average, from: day(-30)))
        #expect(month.days == 30)
        #expect(abs(month.kgPerDay - (-0.05)) < 1e-9)

        let all = try #require(BodyWeightChart.rangeRate(of: average, from: nil))
        #expect(all.days == 90)
        #expect(abs(all.kgPerDay - (-5.5 / 90)) < 1e-9)

        // One point in range is a weight, not a trend.
        #expect(BodyWeightChart.rangeRate(of: average, from: day(-5)) == nil)
    }
}

/// The month grid the history calendar is drawn from.
struct HistoryCalendarTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func aMonthIsLaidOutMondayFirstWithBlanksAroundIt() {
        // 1 December 2026 is a Tuesday; the month has 31 days.
        let weeks = HistoryCalendar.weeks(of: date(2026, 12, 15), calendar: calendar)

        #expect(weeks.count == 5)
        #expect(weeks.allSatisfy { $0.count == 7 })
        #expect(weeks[0] == [nil, date(2026, 12, 1), date(2026, 12, 2), date(2026, 12, 3), date(2026, 12, 4), date(2026, 12, 5), date(2026, 12, 6)])
        #expect(weeks[4][3] == date(2026, 12, 31))
        #expect(weeks[4][4] == nil)
        #expect(weeks.flatMap { $0 }.compactMap { $0 }.count == 31)
    }

    @Test func aMonthStartingOnMondayHasNoLeadingBlanksAndSundayStartsHaveSix() {
        // June 2026 starts on a Monday, November 2026 on a Sunday.
        #expect(HistoryCalendar.weeks(of: date(2026, 6, 10), calendar: calendar)[0][0] == date(2026, 6, 1))
        let november = HistoryCalendar.weeks(of: date(2026, 11, 10), calendar: calendar)
        #expect(november[0] == [nil, nil, nil, nil, nil, nil, date(2026, 11, 1)])
        #expect(november.count == 6)
    }

    @Test func weekdayHeadingsStartOnMonday() {
        var english = calendar
        english.locale = Locale(identifier: "en_GB")
        #expect(HistoryCalendar.weekdaySymbols(calendar: english) == ["M", "T", "W", "T", "F", "S", "S"])
    }
}
