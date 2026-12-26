import XCTest
final class WorkflowTests: XCTestCase {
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
        app.buttons["tab.AR"].tap()
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout:5))
        app.buttons["tab.Home"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["tab.Home"].waitForExistence(timeout:10))
    }
}
