import XCTest

/// Taps through the app with invented data while tools/record_demo.sh records
/// the screen. Skipped in ordinary test runs.
@MainActor
final class DemoTour: XCTestCase {
    private let app = XCUIApplication()

    private func pause(_ seconds: Double = 1.5) { Thread.sleep(forTimeInterval: seconds) }

    /// A slow drag, so the recording shows the content moving.
    private func scroll(_ distance: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: distance > 0 ? 0.7 : 0.35))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -distance)),
                   withVelocity: 500, thenHoldForDuration: 0.1)
        pause(1)
    }

    private func tap(_ identifier: String) {
        let item = app.descendants(matching: .any)[identifier].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 6), "missing: \(identifier)")
        item.tap()
        pause()
    }

    /// Tells the recording script where the tour is, by leaving a file in the
    /// folder it watches. The simulator shares the Mac's file system.
    private func signal(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["DEMO_SIGNALS"] else { return }
        FileManager.default.createFile(atPath: folder + "/" + name, contents: nil)
    }

    func testTour() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DEMO_TOUR"] == "1", "Only run by tools/record_demo.sh")
        continueAfterFailure = false
        app.launchArguments = ["--uitesting", "--reset-store", "--demo-data"]
        app.launch()
        XCTAssertTrue(app.staticTexts["energy.left"].waitForExistence(timeout: 20))
        pause(4)
        signal("start")
        pause(3)

        // Log lunch by describing it; the day's balance follows.
        tap("today.foodDescribe")
        let summary = app.descendants(matching: .any)["food.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        summary.tap()
        summary.typeText("Chicken salad wrap")
        pause(1)
        tap("food.save")
        pause(1.5)

        // The day's energy, broken down.
        tap("today.energy")
        scroll(520)
        app.navigationBars.buttons.firstMatch.tap()
        pause()

        // Swap the next workout for a walk, this once.
        scroll(260)
        tap("today.swap")
        let walk = app.sheets.firstMatch.buttons["Walk"]
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
        pause(1)
        walk.tap()
        pause(2.5)

        // History: workouts and food on a calendar, and a day at a glance.
        app.tabBars.buttons["History"].tap()
        pause(2)
        let twoDaysAgo = Calendar.current.component(.day, from: Date().addingTimeInterval(-2 * 86_400))
        tap("history.day.\(twoDaysAgo)")
        scroll(380)
        pause(1)

        // Body weight over time.
        app.tabBars.buttons["Analytics"].tap()
        pause(2.5)
        app.buttons["7-day average"].firstMatch.tap()
        pause(2)
        app.buttons["1 month"].firstMatch.tap()
        pause(2)

        // Start a strength workout and log the first set.
        app.tabBars.buttons["Plan"].tap()
        pause(1.5)
        // The next strength day, or the template itself: not one already done.
        let template = app.buttons.matching(NSPredicate(
            format: "label CONTAINS 'Full Body Strength' AND NOT (label CONTAINS[c] 'completed')"
        )).firstMatch
        XCTAssertTrue(template.waitForExistence(timeout: 6))
        template.tap()
        pause(1.5)
        tap("template.start")
        XCTAssertTrue(app.staticTexts["workout.exerciseName"].waitForExistence(timeout: 6))
        pause(2.5)
        tap("workout.completeSet")
        XCTAssertTrue(app.staticTexts["workout.restTimer"].waitForExistence(timeout: 4))
        pause(4)

        signal("end")
        pause(3)
    }
}
