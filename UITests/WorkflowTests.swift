import XCTest
final class WorkflowTests: XCTestCase {
    @MainActor private func keep(_ name:String) {
        let image = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        image.name = "PrePro-" + name
        image.lifetime = .keepAlways
        add(image)
    }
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
    @MainActor func testWebPanelAndFocusDismissal() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let ar = app.tabBars.buttons["AR"]
        XCTAssertTrue(ar.waitForExistence(timeout:15))
        ar.tap()
        let create = app.buttons["addPanel"]
        XCTAssertTrue(create.waitForExistence(timeout:6))
        create.tap()
        let address = app.textFields["Google or HTTPS address"]
        XCTAssertTrue(address.waitForExistence(timeout:6))
        address.tap(); address.typeText("example.org")
        app.buttons["Place"].tap()
        let focus = app.buttons["Focus"].firstMatch
        XCTAssertTrue(focus.waitForExistence(timeout:8))
        focus.tap()
        let field = app.textFields["browserAddress"]
        XCTAssertTrue(field.waitForExistence(timeout:8))
        field.tap()
        let destination = "https://example.com/"
        field.typeText(destination)
        XCTAssertEqual(field.value as? String,destination)
        app.buttons["Go"].firstMatch.tap()
        let loading = app.activityIndicators["Loading page"].firstMatch
        XCTAssertTrue(loading.waitForNonExistence(timeout:15))
        keep("Browser")
        app.buttons["browserOptions"].firstMatch.tap()
        let edit = app.buttons["Edit current address"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout:5))
        edit.tap()
        XCTAssertEqual(field.value as? String,destination)
        app.navigationBars.firstMatch.swipeDown()
        XCTAssertTrue(field.waitForNonExistence(timeout:6))
        XCTAssertTrue(focus.isHittable)
        focus.tap()
        XCTAssertTrue(field.waitForExistence(timeout:6))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(focus.waitForExistence(timeout:6))
    }
    @MainActor func testCleanViewSwipeAndTap() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let ar = app.tabBars.buttons["AR"]
        XCTAssertTrue(ar.waitForExistence(timeout:15))
        ar.tap()
        let count = app.staticTexts["panelCount"].firstMatch
        XCTAssertFalse(app.buttons["hideControls"].firstMatch.exists)
        let add = app.buttons["addPanel"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout:6))
        let origin = count.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        origin.press(forDuration:0.08,thenDragTo:origin.withOffset(CGVector(dx:2,dy:170)))
        XCTAssertTrue(add.waitForNonExistence(timeout:5))
        XCTAssertFalse(ar.isHittable)
        keep("Controls-hidden")
        let middle = app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.6))
        middle.press(forDuration:0.08,thenDragTo:middle.withOffset(CGVector(dx:0,dy:-170)))
        XCTAssertTrue(count.waitForExistence(timeout:5))
        XCTAssertTrue(ar.waitForExistence(timeout:5))
        let restored = count.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        restored.press(forDuration:0.08,thenDragTo:restored.withOffset(CGVector(dx:0,dy:170)))
        XCTAssertTrue(add.waitForNonExistence(timeout:5))
        middle.tap()
        XCTAssertTrue(add.waitForExistence(timeout:5))
        XCTAssertTrue(ar.waitForExistence(timeout:5))
        add.tap()
        XCTAssertTrue(app.navigationBars["New panel"].waitForExistence(timeout:5))
        let saved = app.buttons["savedTabs"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:5))
        saved.tap()
        XCTAssertTrue(app.navigationBars["Saved tabs"].waitForExistence(timeout:5))
        app.navigationBars["Saved tabs"].buttons.firstMatch.tap()
        app.buttons["projectsPanel"].firstMatch.tap()
        app.buttons["Place"].firstMatch.tap()
        let more = app.buttons["panelOptions"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout:5))
        more.tap()
        app.buttons["Minimize"].firstMatch.tap()
        let focus = app.buttons["Focus"].firstMatch
        XCTAssertTrue(focus.waitForExistence(timeout:5))
        XCTAssertFalse(focus.isEnabled)
        more.tap()
        let reset = app.buttons["placeInFront"].firstMatch
        XCTAssertTrue(reset.waitForExistence(timeout:5))
        reset.tap()
        XCTAssertTrue(focus.isEnabled)
    }
    @MainActor func testDestinationsAndCreation() throws {
        let app = XCUIApplication()
        app.launch()
        for page in ["Home","Planner","Settings","Studio"] {
            let button = app.tabBars.buttons[page]
            XCTAssertTrue(button.waitForExistence(timeout:15)); button.tap(); keep(page)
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
        keep("Project-list")
        guard tapTopmost("item.Project", in: app) else { XCTFail(app.debugDescription); return }
        let render = app.buttons["render"]
        guard render.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        render.tap()
        guard title.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
        title.tap(); title.typeText("Opening shot"); app.buttons["save"].tap()
        keep("Project-overview")
        guard tapTopmost("item.Render", in: app) else { XCTFail(app.debugDescription); return }
        for label in ["Pause","Resume","Confirm complete"] {
            let control = app.buttons[label].firstMatch
            guard control.waitForExistence(timeout:6) else { XCTFail(app.debugDescription); return }
            if label == "Pause" { keep("Render") }
            control.tap()
        }
        XCTAssertTrue(app.buttons["Restart"].waitForExistence(timeout:5))
        app.tabBars.buttons["AR"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout:5))
        keep("AR-fallback")
        app.tabBars.buttons["Home"].tap()
        keep("Dashboard")
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout:10))
        app.tabBars.buttons["Studio"].tap()
        XCTAssertTrue(app.buttons["item.Project"].firstMatch.waitForExistence(timeout:6))
    }

    @MainActor func testPlannerMove() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let tab = app.tabBars.buttons["Planner"]
        XCTAssertTrue(tab.waitForExistence(timeout:15))
        tab.tap()
        let create = app.buttons["Schedule a task"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout:6))
        create.tap()
        let title = app.textFields["title"]
        XCTAssertTrue(title.waitForExistence(timeout:6))
        title.tap()
        title.typeText("Meet cast")
        app.buttons["save"].tap()
        let handle = app.buttons["moveHandle"].firstMatch
        let tomorrow = app.buttons["dayTarget4"]
        XCTAssertTrue(handle.waitForExistence(timeout:6))
        XCTAssertTrue(tomorrow.isHittable)
        keep("Agenda")
        handle.press(forDuration:1.2,thenDragTo:tomorrow)
        let move = app.buttons["Move work"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout:6))
        move.tap()
        XCTAssertTrue(handle.waitForExistence(timeout:6))
        app.buttons["dayTarget2"].tap()
        XCTAssertTrue(handle.waitForNonExistence(timeout:5))
        app.buttons["dayTarget4"].tap()
        XCTAssertTrue(handle.waitForExistence(timeout:5))
    }
    @MainActor func testSettingsRoutesAndPersistence() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout:15))
        settings.tap()
        for (name,title) in [("App icon","App icon"),("Dashboard","Dashboard"),("Notifications and alarms","Reminders"),
                             ("Widgets and Live Activities","Widgets"),("Appearance","Appearance")] {
            let link = app.buttons[name].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout:6))
            link.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:6))
            keep(name == "Dashboard" ? "Dashboard-options" : title)
            if name != "Appearance" { app.navigationBars.buttons.firstMatch.tap() }
        }
        let control = app.switches["boldText"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout:6))
        if !control.isHittable { app.swipeUp() }
        let before = try XCTUnwrap(control.value as? String)
        control.coordinate(withNormalizedOffset:CGVector(dx:0.91,dy:0.5)).tap()
        let after = try XCTUnwrap(control.value as? String)
        XCTAssertNotEqual(after,before)
        app.terminate(); app.launch()
        XCTAssertTrue(settings.waitForExistence(timeout:15))
        settings.tap(); app.buttons["Appearance"].firstMatch.tap()
        XCTAssertTrue(control.waitForExistence(timeout:6))
        XCTAssertEqual(control.value as? String,after)
        control.coordinate(withNormalizedOffset:CGVector(dx:0.91,dy:0.5)).tap()
    }
    @MainActor func testStudioAndStory() throws {
        let app = XCUIApplication()
        app.launch()
        continueAfterFailure = false
        let tab = app.tabBars.buttons["Studio"]
        XCTAssertTrue(tab.waitForExistence(timeout:15))
        tab.tap()
        let tools = app.buttons["Creative tools"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout:6))
        tools.tap()
        let stories = app.buttons["Stories"].firstMatch
        XCTAssertTrue(stories.waitForExistence(timeout:6))
        keep("Creative-tools")
        stories.tap()
        let create = app.buttons["newRecord"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout:6))
        create.tap()
        let title = app.textFields["title"]
        XCTAssertTrue(title.waitForExistence(timeout:6))
        title.tap()
        title.typeText("Morning light")
        app.buttons["save"].tap()
        XCTAssertTrue(app.buttons["item.Story"].firstMatch.waitForExistence(timeout:8))
    }
    @MainActor func testUncommittedLockSetup() throws {
        let app = XCUIApplication()
        app.launch()
        continueAfterFailure = false
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout:15))
        settings.tap()
        let setup = app.buttons["Set up password"].firstMatch
        for _ in 0..<5 {
            if setup.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(setup.isHittable)
        setup.tap()
        XCTAssertTrue(app.buttons["4 digits"].waitForExistence(timeout:6))
        app.buttons["4 digits"].tap()
        app.buttons["Continue"].tap()
        keep("Password")
        for i in 1...4 { app.buttons["digit\(i)"].tap() }
        XCTAssertTrue(app.staticTexts["Enter again"].waitForExistence(timeout:5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(setup.waitForExistence(timeout:5))
        setup.tap()
        XCTAssertTrue(app.buttons["6 digits"].waitForExistence(timeout:6))
        app.buttons["6 digits"].tap()
        app.buttons["Continue"].tap()
        for i in 1...6 { app.buttons["digit\(i)"].tap() }
        XCTAssertTrue(app.staticTexts["Enter again"].waitForExistence(timeout:5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(setup.waitForExistence(timeout:5))
    }
    @MainActor func testWorkspaceProjectPanel() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let ar = app.tabBars.buttons["AR"]
        XCTAssertTrue(ar.waitForExistence(timeout:15)); ar.tap()
        XCTAssertTrue(app.buttons["addPanel"].waitForExistence(timeout:6))
        app.buttons["addPanel"].tap()
        let choose = app.buttons["projectsPanel"]
        XCTAssertTrue(choose.waitForExistence(timeout:6)); choose.tap()
        app.buttons["Place"].tap()
        XCTAssertTrue(choose.waitForNonExistence(timeout:6))
        let focus = app.buttons["Focus"].firstMatch
        XCTAssertTrue(focus.waitForExistence(timeout:6)); focus.tap()
        let create = app.buttons["panelCreate"]
        XCTAssertTrue(create.waitForExistence(timeout:6)); create.tap()
        let title = app.textFields["title"]
        XCTAssertTrue(title.waitForExistence(timeout:6))
        title.tap(); title.typeText("Studio lighting")
        app.buttons["save"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout:6))
        let project = app.buttons["focusItem"].firstMatch
        XCTAssertTrue(project.waitForExistence(timeout:6))
        keep("Project-panel")
        project.tap()
        XCTAssertTrue(app.buttons["render"].waitForExistence(timeout:8))
    }
    #if targetEnvironment(simulator)
    @MainActor func testZPasswordRemovalPersists() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        func passwordRow(_ title:String) -> XCUIElement {
            let settings = app.tabBars.buttons["Settings"]
            XCTAssertTrue(settings.waitForExistence(timeout:15))
            settings.tap()
            let row = app.buttons[title].firstMatch
            for _ in 0..<4 {
                if row.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(row.isHittable)
            return row
        }
        func enter() {
            XCTAssertTrue(app.buttons["digit4"].waitForExistence(timeout:6))
            for i in [4,3,2,1] { app.buttons["digit"+String(i)].tap() }
        }
        passwordRow("Set up password").tap()
        XCTAssertTrue(app.buttons["4 digits"].waitForExistence(timeout:6))
        app.buttons["4 digits"].tap(); app.buttons["Continue"].tap()
        enter()
        XCTAssertTrue(app.staticTexts["Enter again"].waitForExistence(timeout:6))
        enter()
        XCTAssertTrue(app.buttons["App lock"].firstMatch.waitForExistence(timeout:10))
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Unlock PrePro"].waitForExistence(timeout:10))
        enter()
        passwordRow("App lock").tap()
        let disable = app.buttons["Disable password"]
        XCTAssertTrue(disable.waitForExistence(timeout:6)); disable.tap()
        enter()
        let confirm = app.buttons["confirmDisable"]
        XCTAssertTrue(confirm.waitForExistence(timeout:8)); confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout:8))
        app.terminate(); app.launch()
        XCTAssertTrue(passwordRow("Set up password").isHittable)
    }
    #endif
}
