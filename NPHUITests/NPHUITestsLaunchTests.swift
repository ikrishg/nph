//
//  NPHUITestsLaunchTests.swift
//  NPHUITests
//

import XCTest

final class NPHUITestsLaunchTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchWithScreenshotSeedShowsTodayTab() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshots"]
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Subjects"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Claims"].waitForExistence(timeout: 5))
    }
}
