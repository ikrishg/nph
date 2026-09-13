import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCaptureScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshots"]
        app.launch()

        let out = URL(fileURLWithPath: "/tmp/NPH-build/screenshots")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        func snap(_ name: String) throws {
            let data = app.screenshot().pngRepresentation
            try data.write(to: out.appendingPathComponent(name))
        }

        try snap("01-today.png")

        app.terminate()
        app.launchArguments = ["-screenshots", "-screenshotTab", "subjects"]
        app.launch()
        try snap("02-subjects.png")

        app.terminate()
        app.launchArguments = ["-screenshots", "-screenshotTab", "claims"]
        app.launch()
        try snap("03-claims.png")
    }
}
