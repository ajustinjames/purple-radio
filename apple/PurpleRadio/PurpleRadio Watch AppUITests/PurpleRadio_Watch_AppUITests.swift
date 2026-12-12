import XCTest

/// These run on the watch simulator and take a few minutes, so CI
/// runs only the unit tests; run the full scheme locally before merging app changes.
final class PurpleRadio_Watch_AppUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// A fresh launch has no stored credentials, so `RootView` shows sign-in.
    @MainActor
    func testLaunchShowsSignIn() throws {
        let app = XCUIApplication()
        app.launch()

        let signIn = app.staticTexts["Sign In"]
        let unconfigured = app.staticTexts["Sign-in isn't configured"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 10) || unconfigured.exists)
        XCTAssertFalse(app.staticTexts["No live channels"].exists)
    }

    #if DEBUG && targetEnvironment(simulator)
    @MainActor
    func testRetryAndStopFromLiveList() {
        let app = XCUIApplication()
        app.launchArguments.append("-testFollowedStreams")
        app.launch()

        let channel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Sample Radio")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 10))
        channel.tap()
        XCTAssertTrue(app.staticTexts["Stream ended"].waitForExistence(timeout: 5))
        app.buttons["Try Again"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Connecting"].waitForExistence(timeout: 5))
        app.buttons["Stop"].tap()
        XCTAssertTrue(channel.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Stop"].exists)
    }
    #endif
}
