import XCTest

final class DhammaEchoUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAppLaunchesAndNavigatesTabs() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--scenario", "01-home-listening-light"]
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let teachersTab = app.tabBars.buttons["Teachers"]
        if teachersTab.waitForExistence(timeout: 5) {
            teachersTab.tap()
            let exploreTab = app.tabBars.buttons["Explore"]
            if exploreTab.exists {
                exploreTab.tap()
            }
        }
    }
}
