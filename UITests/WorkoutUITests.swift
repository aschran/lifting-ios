import XCTest

/// Taps through the real screens with made-up data. The rules behind them are tested in WorkoutCore.
@MainActor
final class WorkoutUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ demo: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo]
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

    func testANoteSurvivesTheTimer() {
        let app = launch("sheet-set")
        let note = app.textFields["Note"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        note.typeText("Wider grip")
        // Start lights up 15 seconds after the set.
        Thread.sleep(forTimeInterval: 16)
        XCTAssertEqual(note.value as? String, "Wider grip")
        tap(app, "Save")
        sees(app, "✎")
    }

    func testDraggingToAPoorPlaceWarnsAndWorks() {
        let app = launch("today")
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Reorder'"))
        XCTAssertTrue(handles.firstMatch.waitForExistence(timeout: 10))
        let from = handles.element(boundBy: 2), to = handles.element(boundBy: 0)
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.2, thenDragTo: to.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.2)
        sees(app, "Put the order back")
    }
}
