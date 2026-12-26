import XCTest
final class WorkflowTests: XCTestCase {
    private func tapWhenHittable(_ element: XCUIElement, in app: XCUIApplication) {
        if element.isHittable { element.tap(); return }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.01, thenDragTo: end)
        if element.isHittable { element.tap(); return }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
    }
    @MainActor func testDestinationsAndCreation() throws {
        let app = XCUIApplication()
        app.launch()
        for page in ["Home","Studio","Planner","Settings","Projects"] {
            let button = app.buttons["tab."+page]
            XCTAssertTrue(button.waitForExistence(timeout:15)); button.tap()
        }
        let add = app.buttons["newRecord"]
        XCTAssertTrue(add.waitForExistence(timeout:5)); add.tap()
        let title = app.textFields["title"]
        guard title.waitForExistence(timeout:8) else { XCTFail(app.debugDescription); return }
        title.tap(); title.typeText("First film")
        app.buttons["save"].tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'First film'")).firstMatch.waitForExistence(timeout:6))
        let project = app.descendants(matching:.any)["item.Project"].firstMatch
        guard project.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        tapWhenHittable(project, in: app)
        let render = app.buttons["render"]
        guard render.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        tapWhenHittable(render, in: app)
        guard title.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        title.tap(); title.typeText("Opening shot"); app.buttons["save"].tap()
        let job = app.descendants(matching:.any)["item.Render"].firstMatch
        guard job.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        tapWhenHittable(job, in: app)
        for label in ["Pause","Resume","Confirm complete"] {
            let control = app.buttons[label].firstMatch
            guard control.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
            tapWhenHittable(control, in: app)
        }
        XCTAssertTrue(app.buttons["Restart"].waitForExistence(timeout:5))
        app.buttons["tab.AR"].tap()
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout:5))
        app.buttons["tab.Home"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout:10))
        app.buttons["tab.Projects"].tap()
        XCTAssertTrue(project.waitForExistence(timeout:6))
    }
}
