//
//  NPHUITests.swift
//  NPHUITests
//

import XCTest

final class NPHUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMainTabsSmokeWithScreenshotSeed() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshots"]
        app.launch()

        let todayTab = app.tabBars.buttons["Today"]
        XCTAssertTrue(todayTab.waitForExistence(timeout: 10))

        let subjectsTab = app.tabBars.buttons["Subjects"]
        let claimsTab = app.tabBars.buttons["Claims"]
        XCTAssertTrue(subjectsTab.waitForExistence(timeout: 5))
        XCTAssertTrue(claimsTab.waitForExistence(timeout: 5))

        let percentElement = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "%"))
            .firstMatch
        XCTAssertTrue(percentElement.waitForExistence(timeout: 10), "Today should show aggregate attendance %")

        subjectsTab.tap()
        let subjectRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "CSC[0-9]{3}"))
            .firstMatch
        XCTAssertTrue(subjectRow.waitForExistence(timeout: 10), "Subjects should list at least one course code")

        claimsTab.tap()
        let segmented = app.segmentedControls.firstMatch
        XCTAssertTrue(segmented.waitForExistence(timeout: 10), "Claims should show status segmented filter")
        // Active segment label carries the count ("All 52"), so match by prefix.
        let allSegment = segmented.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "All"))
            .firstMatch
        XCTAssertTrue(allSegment.waitForExistence(timeout: 5))
    }
}
