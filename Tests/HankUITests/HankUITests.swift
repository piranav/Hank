import XCTest

final class HankUITests: XCTestCase {
  func testWelcomeAndLauncherKeyboardFlow() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--ui-testing", "--reset-onboarding"]
    app.launch()

    XCTAssertTrue(app.windows["Welcome to Hank"].waitForExistence(timeout: 3))
    app.buttons["Get Started"].click()
    XCTAssertTrue(app.textFields["Hank search"].waitForExistence(timeout: 3))
    app.textFields["Hank search"].typeText("Safari")
    app.typeKey("k", modifierFlags: .command)
    XCTAssertTrue(app.tables["Hank results"].exists)
    app.typeKey(.escape, modifierFlags: [])
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertFalse(app.textFields["Hank search"].exists)
  }
}
