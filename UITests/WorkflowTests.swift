import XCTest
final class WorkflowTests: XCTestCase {
    private func tapTopmost(_ id: String, in app: XCUIApplication) -> Bool {
        let query = app.buttons.matching(identifier: id)
        guard query.firstMatch.waitForExistence(timeout: 6),
              let target = query.allElementsBoundByIndex.filter({ !$0.frame.isEmpty }).min(by: { $0.frame.minY < $1.frame.minY }) else {
            return false
        }
        if target.isHittable { target.tap() }
        else { target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        return true
    }
    @MainActor func testDestinationsAndCreation() throws {
        let app = XCUIApplication()
        app.launch()
        for page in ["Home","Planner","Settings","Studio"] {
            let button = app.tabBars.buttons[page]
            XCTAssertTrue(button.waitForExistence(timeout:15)); button.tap()
        }
        let add = app.buttons["newRecord"]
        XCTAssertTrue(add.waitForExistence(timeout:5)); add.tap()
        let projectChoice = app.buttons["createProject"].firstMatch
        if projectChoice.waitForExistence(timeout:3) { projectChoice.tap() } else { app.buttons["Project"].firstMatch.tap() }
        let title = app.textFields["title"]
        guard title.waitForExistence(timeout:8) else { XCTFail(app.debugDescription); return }
        title.tap(); title.typeText("First film")
        app.buttons["save"].tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS 'First film'")).firstMatch.waitForExistence(timeout:6))
        guard tapTopmost("item.Project", in: app) else { XCTFail(app.debugDescription); return }
        let render = app.buttons["render"]
        guard render.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        render.tap()
        guard title.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        title.tap(); title.typeText("Opening shot"); app.buttons["save"].tap()
        guard tapTopmost("item.Render", in: app) else { XCTFail(app.debugDescription); return }
        for label in ["Pause","Resume","Confirm complete"] {
            let control = app.buttons[label].firstMatch
            guard control.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
            control.tap()
        }
        XCTAssertTrue(app.buttons["Restart"].waitForExistence(timeout:5))
        app.tabBars.buttons["AR"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout:5))
        app.tabBars.buttons["Home"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout:10))
        app.tabBars.buttons["Studio"].tap()
        XCTAssertTrue(app.buttons["item.Project"].firstMatch.waitForExistence(timeout:6))
    }
}
