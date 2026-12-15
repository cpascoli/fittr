import XCTest

final class WorkoutFlowUITests: XCTestCase {
    /// Skipping, finishing and moving between exercises are hold-to-confirm, so a
    /// tap does nothing. The press runs a little past the hold so the timer has
    /// definitely fired by the time the finger lifts.
    private let hold: TimeInterval = 2.6

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCoreStrengthWorkoutFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()

        let planTab = app.tabBars.buttons["Plan"]
        XCTAssertTrue(planTab.waitForExistence(timeout: 8))
        planTab.tap()

        let template = app.staticTexts["Full Body Strength"].firstMatch
        XCTAssertTrue(template.waitForExistence(timeout: 6))
        template.tap()

        let start = app.buttons["template.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        let exercise = app.staticTexts["workout.exerciseName"]
        XCTAssertTrue(exercise.waitForExistence(timeout: 5))
        // Wait for the name rather than sampling it once: the element exists
        // before the new workout's first exercise has been laid into it, and
        // reading it immediately made this fail only when the whole suite ran.
        let named = expectation(
            for: NSPredicate(format: "label CONTAINS %@", "Goblet Squat"),
            evaluatedWith: exercise
        )
        XCTAssertEqual(XCTWaiter.wait(for: [named], timeout: 8), .completed)

        let complete = app.buttons["workout.completeSet"]
        XCTAssertTrue(complete.waitForExistence(timeout: 3))
        complete.tap()

        XCTAssertTrue(app.staticTexts["workout.restTimer"].waitForExistence(timeout: 3))

        if app.buttons["workout.skipRest"].waitForExistence(timeout: 2) {
            app.buttons["workout.skipRest"].tap()
        }

        if complete.waitForExistence(timeout: 3) {
            complete.tap()
        }

        if app.buttons["workout.finishExercise"].waitForExistence(timeout: 3) {
            app.buttons["workout.finishExercise"].press(forDuration: hold)
        }

        app.buttons["workout.menu"].tap()
        app.buttons["Finish workout"].tap()
        let confirmFinish = app.buttons["workout.confirm.hold"]
        XCTAssertTrue(confirmFinish.waitForExistence(timeout: 3))
        confirmFinish.press(forDuration: hold)

        let save = app.buttons["workout.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 6))
        save.tap()

        app.tabBars.buttons["History"].tap()
        // The row reads "<date> — <name>, <summary>", so assert on the row's
        // identifier and match the name by containment rather than equality.
        let historyRow = app.buttons["history.row"].firstMatch
        XCTAssertTrue(historyRow.waitForExistence(timeout: 6))
        XCTAssertTrue(historyRow.label.contains("Full Body Strength"))
    }

    /// The plank timer is useless if you have to scroll to start it. This broke
    /// twice while the hold timer was being laid out, so it is asserted.
    func testPlankHoldTimerIsReachableWithoutScrolling() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()

        // Started from the template rather than `today.start`: the plank only
        // exists in the strength workout, so going through Today made this pass
        // on Mondays and Thursdays and fail every other day — on Tuesday it
        // opened Easy Cardio and skipped straight past the end of the workout.
        let planTab = app.tabBars.buttons["Plan"]
        XCTAssertTrue(planTab.waitForExistence(timeout: 10))
        planTab.tap()

        let template = app.staticTexts["Full Body Strength"].firstMatch
        XCTAssertTrue(template.waitForExistence(timeout: 6))
        template.tap()

        let start = app.buttons["template.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        XCTAssertTrue(app.staticTexts["workout.exerciseName"].waitForExistence(timeout: 6))

        // Skip the six weighted exercises to reach the plank.
        for _ in 0..<6 {
            app.buttons["workout.menu"].tap()
            app.buttons["Skip exercise"].tap()
            let confirmSkip = app.buttons["workout.confirm.hold"]
            XCTAssertTrue(confirmSkip.waitForExistence(timeout: 3))
            confirmSkip.press(forDuration: hold)
            XCTAssertTrue(confirmSkip.waitForNonExistence(timeout: 3))
        }

        let startHold = app.buttons["workout.startHold"]
        XCTAssertTrue(startHold.waitForExistence(timeout: 5))
        XCTAssertTrue(startHold.isHittable, "START HOLD must be on screen without scrolling")

        startHold.tap()
        XCTAssertTrue(app.buttons["workout.stopHold"].waitForExistence(timeout: 3))
    }


    /// Food is logged from Today in two taps, shows there at once, and lands in
    /// the food log where it can be reopened.
    func testLoggingFoodFromToday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()

        let describe = app.buttons["today.foodDescribe"]
        XCTAssertTrue(describe.waitForExistence(timeout: 8))
        describe.tap()

        let summary = app.descendants(matching: .any)["food.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let save = app.buttons["food.save"]
        XCTAssertFalse(save.isEnabled, "An empty entry should not be saveable")
        summary.tap()
        summary.typeText("Cappuccino and a croissant")
        keep(app, "food-editor")
        save.tap()

        XCTAssertTrue(app.staticTexts["Cappuccino and a croissant"].waitForExistence(timeout: 5))
        keep(app, "food-today")

        app.buttons["today.foodLog"].tap()
        let row = app.buttons["food.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        keep(app, "food-log")
        row.tap()
        XCTAssertTrue(app.navigationBars["Edit entry"].waitForExistence(timeout: 5))
        keep(app, "food-edit")
    }

    /// A logged meal gets its calories and moves the day's balance, and the
    /// day page breaks the balance down.
    func testLoggedFoodCountsAgainstTheDay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()

        let left = app.staticTexts["energy.left"]
        XCTAssertTrue(left.waitForExistence(timeout: 8))
        // Nothing eaten: the seeded profile is 97 kg, 6 kg over the weight the
        // 1,750 resting figure is for, so resting is 1,810; less the 500 target.
        XCTAssertEqual(left.label, "1,310")

        app.buttons["today.foodDescribe"].tap()
        let summary = app.descendants(matching: .any)["food.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        summary.tap()
        summary.typeText("Pad thai")
        app.buttons["food.save"].tap()

        // The test estimator answers 400 kcal, a tenth of which is digestion.
        let updated = expectation(for: NSPredicate(format: "label == %@", "950"), evaluatedWith: left)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 8), .completed)
        keep(app, "energy-today")

        app.buttons["today.energy"].tap()
        XCTAssertTrue(app.staticTexts["Resting"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Pad thai"].exists)
        keep(app, "energy-day")

        // History shows the same day: the meal, and the day's energy in a line.
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["history.month"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["history.food"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No workout this day."].exists)
        keep(app, "history")
        app.buttons["history.previousMonth"].tap()
        XCTAssertTrue(app.staticTexts["No food logged this day."].waitForExistence(timeout: 5))
        keep(app, "history-previous-month")
    }

    /// The next workout can be swapped for another from Today, and swapped back.
    func testSwappingTheNextWorkoutFromToday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()

        let name = app.staticTexts["today.nextName"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        // On a rest day the card has nothing to swap; the unit tests cover the rule.
        let swap = app.buttons["today.swap"]
        try XCTSkipUnless(swap.waitForExistence(timeout: 3), "Next card is a rest day")
        let planned = name.label

        swap.tap()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        keep(app, "swap-choices")
        let choice = sheet.buttons.element(boundBy: 0)
        let chosen = choice.label
        choice.tap()
        let changed = expectation(for: NSPredicate(format: "label == %@", chosen), evaluatedWith: name)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["Instead of \(planned), this once."].exists)
        keep(app, "swap-done")

        swap.tap()
        app.sheets.firstMatch.buttons["Back to \(planned)"].tap()
        let restored = expectation(for: NSPredicate(format: "label == %@", planned), evaluatedWith: name)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
    }

    /// The profile opens from Today and holds what is about the person;
    /// Settings no longer has it.
    func testProfileOpensFromToday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()

        let profile = app.buttons["today.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["BMI now"].exists)
        keep(app, "profile")
        app.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["profile.resting"].waitForExistence(timeout: 3))
        keep(app, "profile-energy")
        app.buttons["Done"].tap()

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Edit profile"].exists)
    }

    /// Analytics is the one screen that turns: on its side it is the
    /// body-weight chart alone, and every other screen stays upright.
    func testBodyWeightChartFillsTheScreenInLandscape() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-store"]
        app.launch()
        defer { XCUIDevice.shared.orientation = .portrait }

        let analytics = app.tabBars.buttons["Analytics"]
        XCTAssertTrue(analytics.waitForExistence(timeout: 8))
        analytics.tap()
        XCTAssertTrue(app.navigationBars["Analytics"].waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        let average = app.buttons["7-day average"]
        XCTAssertTrue(average.waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.buttons["1 year"].exists)
        XCTAssertGreaterThan(app.windows.firstMatch.frame.width, app.windows.firstMatch.frame.height)
        average.tap()
        keep(app, "weight-landscape")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Today"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.staticTexts["energy.left"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(app.windows.firstMatch.frame.height, app.windows.firstMatch.frame.width)
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        // The whole screen, not the app's window: a window screenshot taken in
        // landscape comes out cropped to the portrait frame.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
