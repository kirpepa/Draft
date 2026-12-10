import XCTest

final class AuthJourneyTests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launchEnvironment["DEMO_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        return app
    }

    private func enter(_ value: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(value + "\n")
    }

    func testRegisterRelaunchLogoutAndSignIn() {
        let app = launch()
        app.buttons["startRegister"].tap()
        enter("Anna", into: app.textFields["firstName"])
        enter("Ivanova", into: app.textFields["lastName"])
        enter("89991234567", into: app.textFields["contact"])
        app.buttons["next"].tap()
        enter("correct123", into: app.secureTextFields["password"])
        enter("correct123", into: app.secureTextFields["confirmation"])
        app.buttons["createAccount"].tap()
        let home = app.buttons["openHome"]
        XCTAssertTrue(home.waitForExistence(timeout: 8))
        home.tap()
        XCTAssertTrue(app.staticTexts["emptyProjects"].exists)

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["emptyProjects"].waitForExistence(timeout: 8))
        app.buttons["accountMenu"].tap()
        app.buttons["Выйти из аккаунта"].tap()
        let login = app.buttons["startLogin"]
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        login.tap()
        enter("+79991234567", into: app.textFields["contact"])
        enter("correct123", into: app.secureTextFields["password"])
        app.buttons["submitLogin"].tap()
        XCTAssertTrue(app.staticTexts["emptyProjects"].waitForExistence(timeout: 8))
    }

    func testInvalidContactStaysOnFormWithInlineError() {
        let app = launch()
        app.buttons["startRegister"].tap()
        XCTAssertFalse(app.buttons["next"].isEnabled)
        enter("Anna", into: app.textFields["firstName"])
        enter("Ivanova", into: app.textFields["lastName"])
        enter("anna@", into: app.textFields["contact"])
        app.buttons["next"].tap()
        XCTAssertTrue(app.staticTexts["Ошибка. Введите корректную почту"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["firstName"].value as? String, "Anna")
    }
}
