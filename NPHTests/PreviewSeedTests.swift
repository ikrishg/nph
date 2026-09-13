import XCTest
import SwiftData
@testable import NPH

final class PreviewSeedTests: XCTestCase {
    @MainActor
    func testBScCSScreenshotSeedMeetsMarketingThresholds() throws {
        let container = PreviewContainer.make()
        let context = container.mainContext
        let subjects = try context.fetch(FetchDescriptor<Subject>())
        let classes = try context.fetch(FetchDescriptor<ClassInstance>())
        let claims = try context.fetch(FetchDescriptor<Claim>())

        XCTAssertGreaterThanOrEqual(subjects.count, 12, "Need ≥12 courses for screenshots")
        XCTAssertGreaterThanOrEqual(classes.count, 300, "Need ≥300 class hours for screenshots")
        XCTAssertGreaterThanOrEqual(claims.count, 50, "Need ≥50 claims for screenshots")
    }
}
