import XCTest

final class LuminoStudyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSplashCanBeHeldForReview() throws {
        let app = XCUIApplication()
        launch(app, holdSplash: true)

        XCTAssertTrue(app.otherElements["splashScreen"].waitForExistence(timeout: 5))
        let loadingAnnouncement = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Cargando Lumino Study"))
            .firstMatch
        XCTAssertTrue(loadingAnnouncement.exists)
    }

    @MainActor
    func testStartupContinuesToLogin() throws {
        let app = XCUIApplication()
        launch(app)

        XCTAssertTrue(app.staticTexts["Bienvenido de nuevo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["loginEmailField"].exists)
        XCTAssertTrue(app.secureTextFields["loginPasswordField"].exists)
        XCTAssertTrue(app.buttons["loginSubmitButton"].exists)
    }

    @MainActor
    func testSyntheticFixtureLoginShowsSessionWithoutNavigation() throws {
        let app = XCUIApplication()
        launch(app)
        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 5))

        app.textFields["loginEmailField"].tap()
        app.textFields["loginEmailField"].typeText("docente@synthetic.example")
        app.secureTextFields["loginPasswordField"].tap()
        app.secureTextFields["loginPasswordField"].typeText("SyntheticPass123!")
        app.buttons["loginSubmitButton"].tap()

        XCTAssertTrue(sessionPanel(in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Bienvenido de nuevo"].exists, "MOB.1.3 contiene la navegación posterior al login.")
        XCTAssertTrue(app.buttons["logoutButton"].exists)
    }

    @MainActor
    func testPasswordVisibilityAndEmailKeyboard() throws {
        let app = XCUIApplication()
        launch(app)
        let email = app.textFields["loginEmailField"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2))

        let password = app.secureTextFields["loginPasswordField"]
        password.tap()
        password.typeText("synthetic")
        app.buttons["togglePasswordVisibility"].tap()

        XCTAssertTrue(app.buttons["Ocultar contraseña"].exists)
        XCTAssertTrue(app.textFields["loginPasswordField"].exists)
    }

    @MainActor
    func testAccessibilityDynamicTypeKeepsLoginScrollableWithinSafeArea() throws {
        let app = XCUIApplication()
        launch(app, accessibilitySize: true)

        XCTAssertTrue(app.staticTexts["Bienvenido de nuevo"].waitForExistence(timeout: 5))
        let login = app.scrollViews["loginScreen"]
        XCTAssertTrue(login.exists)
        login.swipeUp()
        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.secureTextFields["loginPasswordField"].exists)
        XCTAssertTrue(app.buttons["loginSubmitButton"].exists)
    }

    @MainActor
    func testLoadingAndRejectedFixtureCredentials() throws {
        let app = XCUIApplication()
        launch(app)
        let email = app.textFields["loginEmailField"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("invalid@demo.lumino")
        let password = app.secureTextFields["loginPasswordField"]
        password.tap()
        password.typeText("SyntheticPass123!")
        app.buttons["loginSubmitButton"].tap()

        let loginButton = app.buttons["loginSubmitButton"]
        XCTAssertTrue(loginButton.label.contains("Validando"))
        XCTAssertFalse(loginButton.isEnabled)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "No pudimos validar tus credenciales")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testLoginRequiresValidEmailAndPassword() throws {
        let app = XCUIApplication()
        launch(app)
        XCTAssertTrue(app.buttons["loginSubmitButton"].waitForExistence(timeout: 5))
        app.buttons["loginSubmitButton"].tap()
        let emailError = app.staticTexts["emailError"]
        XCTAssertTrue(emailError.waitForExistence(timeout: 3))
        XCTAssertEqual(emailError.label, "Escribe un correo electrónico válido.")
        app.scrollViews["loginScreen"].swipeUp()
        let passwordError = app.staticTexts["passwordError"]
        XCTAssertTrue(passwordError.waitForExistence(timeout: 3))
        XCTAssertEqual(passwordError.label, "Escribe tu contraseña.")
    }

    @MainActor
    func testRecoveryIsClearlyMarkedAsPendingIntegration() throws {
        let app = XCUIApplication()
        launch(app)
        let recoveryButton = app.buttons["passwordRecoveryNoticeButton"]
        XCTAssertTrue(recoveryButton.waitForExistence(timeout: 5))
        recoveryButton.tap()

        XCTAssertTrue(app.alerts["Recuperación de contraseña"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "no está disponible en esta fase")).firstMatch.exists)
    }

    @MainActor
    func testLogoutClearsLocalSession() throws {
        let app = XCUIApplication()
        launch(app)
        signInToFixture(app)
        XCTAssertTrue(app.buttons["logoutButton"].waitForExistence(timeout: 5))
        app.buttons["logoutButton"].tap()

        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "La sesión se cerró en este dispositivo")).firstMatch.exists)
    }

    @MainActor
    func testLogoutAllExplainsAccessTokenExpiryAndClearsLocalSession() throws {
        let app = XCUIApplication()
        launch(app)
        signInToFixture(app)
        XCTAssertTrue(app.buttons["logoutAllButton"].waitForExistence(timeout: 5))
        app.buttons["logoutAllButton"].tap()
        XCTAssertTrue(app.buttons["Cerrar todas las sesiones"].waitForExistence(timeout: 2))
        app.buttons.matching(identifier: "Cerrar todas las sesiones").element(boundBy: 1).tap()

        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Los tokens de acceso vigentes pueden continuar hasta expirar")).firstMatch.exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            launch(app)
        }
    }

    @MainActor
    private func signInToFixture(_ app: XCUIApplication) {
        let email = app.textFields["loginEmailField"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("teacher@synthetic.example")
        let password = app.secureTextFields["loginPasswordField"]
        password.tap()
        password.typeText("SyntheticPass123!")
        app.buttons["loginSubmitButton"].tap()
        XCTAssertTrue(sessionPanel(in: app).waitForExistence(timeout: 5))
    }

    @MainActor
    private func launch(
        _ app: XCUIApplication,
        holdSplash: Bool = false,
        accessibilitySize: Bool = false
    ) {
        app.launchArguments = ["--ui-test-auth-fixture"]
        if accessibilitySize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        if holdSplash {
            app.launchArguments.append("--lumino-hold-splash")
        }
        app.launch()
    }

    @MainActor
    private func sessionPanel(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "authenticatedSessionPanel").firstMatch
    }
}
