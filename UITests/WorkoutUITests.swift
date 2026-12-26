import XCTest

/// Taps through the real screens with made-up data. The rules behind them are tested in WorkoutCore.
@MainActor
final class WorkoutUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ demo: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo] + more
        app.launch()
        return app
    }

    private func tap(_ app: XCUIApplication, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 10), "No button \(name)", file: file, line: line)
        // Buttons that move the workout on ignore taps for a second after a change.
        Thread.sleep(forTimeInterval: 1.1)
        // A sheet can have a button with the same name as one on the screen behind it.
        let same = app.buttons.matching(identifier: name).allElementsBoundByIndex
        (same.last { $0.isHittable } ?? same[0]).tap()
    }

    private func tapFirst(_ app: XCUIApplication, startingWith name: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No button \(name)", file: file, line: line)
        Thread.sleep(forTimeInterval: 1.1)
        button.tap()
    }

    private func sees(_ app: XCUIApplication, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10), "Can't see \(text)", file: file, line: line)
    }

    func testFromStartToHistory() {
        let app = launch("today")
        tap(app, "start-workout")
        tap(app, "start-set")
        tap(app, "More reps")
        tap(app, "Less reps")
        tap(app, "rir-2")
        sees(app, "Rest")
        XCTAssertFalse(app.buttons["start-set"].isEnabled, "Start works too early")
        let ready = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["start-set"])
        wait(for: [ready], timeout: 18)
        tap(app, "start-set")
        tap(app, "Undo start")
        sees(app, "Rest")
        tap(app, "History")
        tap(app, "Today")
        tap(app, "Something wrong?")
        tap(app, "End or cancel workout")
        let end = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'End now and save'")).firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 10))
        end.tap()
        tap(app, "Too tired")
        tap(app, "finish")
        sees(app, "Next time")
        tap(app, "next-time-ok")
        tap(app, "History")
        sees(app, "Today")
    }

    func testPainChangesOnlyThatExercise() {
        let app = launch("ready")
        tap(app, "Something wrong?")
        tap(app, "It hurts")
        XCTAssertFalse(app.buttons["Stop bench for today"].exists, "Nothing is offered before a place is chosen")
        tap(app, "Somewhere else")
        tap(app, "Stop bench for today")
        sees(app, "Row")
        XCTAssertTrue(app.buttons["start-set"].waitForExistence(timeout: 10))
    }

    func testReportingPainInAnExercisesLastSet() {
        let app = launch("last")
        tapFirst(app, startingWith: "✓ Bench")
        tapFirst(app, startingWith: "Set 4")
        tap(app, "It hurt")
        tap(app, "Somewhere else")
        tap(app, "Save")
        XCTAssertTrue(app.buttons["start-set"].waitForExistence(timeout: 10))
        tapFirst(app, startingWith: "Set 4")
        sees(app, "You reported that this hurt.")
    }

    func testANoteSurvivesTheTimer() {
        let app = launch("sheet-set")
        let note = app.textFields["Note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        note.typeText("Wider grip")
        // Start lights up 15 seconds after the set.
        Thread.sleep(forTimeInterval: 16)
        XCTAssertEqual(note.value as? String, "Wider grip")
        picture("keyboard-note")
        XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "No Done above the keyboard")
        tap(app, "Save")
        sees(app, "Set 1 ✎")
    }

    func testANoteSurvivesClosingItsSheet() {
        let app = launch("sheet-set")
        let note = app.textFields["Note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        note.typeText("Wider grip")
        tap(app, "Close")
        sees(app, "Set 1 ✎")
    }

    func testTypingAWeight() {
        let app = launch("sheet-weight")
        tap(app, "185 lb. Type a weight")
        let field = app.textFields["Weight"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.typeText(XCUIKeyboardKey.delete.rawValue + "2.5")
        picture("keyboard-weight")
        XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "No Done above the keyboard")
        tap(app, "Done")
        tap(app, "Use 182.5 for sets 1 to 4")
        sees(app, "182.5 lb")
    }

    /// The real Dynamic Island, held open on the Home Screen.
    func testTheTimerPopUp() {
        let app = launch("island")
        XCTAssertTrue(app.buttons["start-set"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 10)
        picture("island-closed")
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 2)
        picture("island-rest")
        func tapHere(_ name: String, then shot: String) {
            let button = home.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), "No \(name) in the pop-up")
            // Taps within a second of a change are ignored.
            Thread.sleep(forTimeInterval: 1.1)
            button.tap()
            Thread.sleep(forTimeInterval: 3)
            picture(shot)
        }
        tapHere("Start early", then: "island-lifting")
        tapHere("More reps", then: "island-more")
        tapHere("2 reps in reserve, target", then: "island-saved")
        tapHere("Fix last set", then: "island-fix")
        tapHere("1 reps in reserve", then: "island-fixed")
        // Closes it.
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        Thread.sleep(forTimeInterval: 5)
        picture("island-closed-again")
        app.activate()
        sees(app, "8 reps · 1 RIR")
    }

    /// The pop-up goes on counting after zero, with the app in the background.
    func testTheTimerPopUpAfterZero() {
        let app = launch("island-zero")
        XCTAssertTrue(app.buttons["start-set"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 70)
        picture("zero-closed")
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 2)
        picture("zero-open")
        Thread.sleep(forTimeInterval: 6)
        picture("zero-open-later")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        Thread.sleep(forTimeInterval: 3)
        // Notifications show it as the locked screen does.
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.005)).press(
            forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)))
        Thread.sleep(forTimeInterval: 3)
        picture("zero-locked")
    }

    /// Saved with the other pictures of the screens.
    private func picture(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lifting-shots/\(name).png"))
    }

    func testDraggingToAPoorPlaceWarnsAndWorks() {
        let app = launch("today")
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertTrue(handles.firstMatch.waitForExistence(timeout: 10))
        let from = handles.element(boundBy: 2), to = handles.element(boundBy: 0)
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.2, thenDragTo: to.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.2)
        sees(app, "Put the order back")
    }

    /// With large text, the end of the list is below the screen.
    func testDraggingToTheEdgeScrolls() {
        let app = launch("dragging-far", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertTrue(handles.firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(handles.element(boundBy: 2).isHittable, "Everything fits, so this tests nothing")
        app.swipeDown()
        let from = handles.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.86)),
                   withVelocity: .slow, thenHoldForDuration: 4)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(handles.element(boundBy: 2).label.hasPrefix("Reorder Bench"), handles.element(boundBy: 2).label)
        picture("dragged-far")
    }

    /// Clocks and buttons change without a tap.
    func testTheRestClockRuns() {
        let app = launch("rest-start")
        let start = app.buttons["Start early"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(start.isEnabled)
        Thread.sleep(forTimeInterval: 16)
        XCTAssertTrue(start.isEnabled)
    }
}
