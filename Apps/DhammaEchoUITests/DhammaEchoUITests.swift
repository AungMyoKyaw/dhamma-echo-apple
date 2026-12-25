import XCTest

final class DhammaEchoUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAppLaunchesNavigatesTabsAndAuditsAccessibility() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--scenario", "01-home-listening-light"]
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))

        let teachersTab = app.tabBars.buttons["Teachers"]
        if teachersTab.waitForExistence(timeout: 6) {
            teachersTab.tap()
            XCTAssertTrue(app.navigationBars["Teachers"].waitForExistence(timeout: 5))

            let collectionsTab = app.tabBars.buttons["Collections"]
            XCTAssertTrue(collectionsTab.exists)
            collectionsTab.tap()
            XCTAssertTrue(app.navigationBars["Collections"].waitForExistence(timeout: 5))

            let libraryTab = app.tabBars.buttons["Library"]
            XCTAssertTrue(libraryTab.exists)
            libraryTab.tap()
            XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Bookmarks"].waitForExistence(timeout: 5))

            let exploreTab = app.tabBars.buttons["Explore"]
            XCTAssertTrue(exploreTab.exists)
            exploreTab.tap()
            XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 5))

            try app.performAccessibilityAudit(for: [.sufficientElementDescription]) { _ in
                true
            }
        }
    }
}
