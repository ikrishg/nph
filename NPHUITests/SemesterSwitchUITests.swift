//
//  SemesterSwitchUITests.swift
//  NPHUITests
//

import XCTest

final class SemesterSwitchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSwitchBetweenTwoSemesters() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestTwoSemesters"]
        app.launch()

        app.tabBars.buttons["Subjects"].tap()

        let semesterButton = app.buttons["Semester"]
        XCTAssertTrue(semesterButton.waitForExistence(timeout: 5))

        semesterButton.tap()
        app.buttons["Alpha Semester"].tap()
        attachScreenshot(named: "semester-alpha", app: app)

        semesterButton.tap()
        app.buttons["Beta Semester"].tap()
        attachScreenshot(named: "semester-beta", app: app)
    }

    private func attachScreenshot(named name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
