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
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
