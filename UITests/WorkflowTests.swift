import XCTest
final class WorkflowTests: XCTestCase {
    private func hittable(_ id: String, in app: XCUIApplication) -> XCUIElement? {
        app.buttons.matching(identifier: id).allElementsBoundByIndex.first(where: \.isHittable)
            ?? app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex.first(where: \.isHittable)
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
        guard app.buttons["item.Project"].firstMatch.waitForExistence(timeout:6),
              let project = hittable("item.Project", in: app) else { XCTFail(app.debugDescription); return }
        project.tap()
        let render = app.buttons["render"]
        guard render.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        render.tap()
        guard title.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        title.tap(); title.typeText("Opening shot"); app.buttons["save"].tap()
        guard app.buttons["item.Render"].firstMatch.waitForExistence(timeout:6),
              let job = hittable("item.Render", in: app) else { XCTFail(app.debugDescription); return }
        job.tap()
        for label in ["Pause","Resume","Confirm complete"] {
            let control = app.buttons[label].firstMatch
            guard control.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
            control.tap()
        }
        XCTAssertTrue(app.buttons["Restart"].waitForExistence(timeout:5))
        app.buttons["tab.AR"].tap()
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout:5))
        app.buttons["tab.Home"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout:10))
        app.buttons["tab.Projects"].tap()
        XCTAssertTrue(app.buttons["item.Project"].firstMatch.waitForExistence(timeout:6))
    }
}
