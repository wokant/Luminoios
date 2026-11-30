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
    func testSyntheticFixtureLoginOpensSingleAuthorizedPortal() throws {
        let app = XCUIApplication()
        launch(app, scenario: "student")
        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 5))

        app.textFields["loginEmailField"].tap()
        app.textFields["loginEmailField"].typeText("docente@synthetic.example")
        app.secureTextFields["loginPasswordField"].tap()
        app.secureTextFields["loginPasswordField"].typeText("SyntheticPass123!")
        app.buttons["loginSubmitButton"].tap()

        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Inicio"].exists)
        XCTAssertTrue(app.tabBars.buttons["Asignaturas"].exists)
        XCTAssertTrue(app.tabBars.buttons["Tareas"].exists)
    }

    @MainActor
    func testSystemLanguageRendersAcrossOperationalScreensAndCapturesEvidence() throws {
        let evidenceScreens: [(language: String, scenario: String, screen: String, name: String)] = [
            ("es", "splash", "splashScreen", "splash"),
            ("es", "login", "loginScreen", "login"),
            ("es", "multi-institution", "institutionSelectionScreen", "institutions"),
            ("es", "multi-role", "roleSelectionScreen", "profiles"),
            ("es", "student", "portalShell-STUDENT", "portal"),
            ("en", "splash", "splashScreen", "splash"),
            ("en", "login", "loginScreen", "login"),
            ("en", "multi-institution", "institutionSelectionScreen", "institutions"),
            ("en", "multi-role", "roleSelectionScreen", "profiles"),
            ("en", "student", "portalShell-STUDENT", "portal")
        ]

        for evidence in evidenceScreens {
            let app = XCUIApplication()
            let isEnglish = evidence.language == "en"
            launch(
                app,
                holdSplash: evidence.scenario == "splash",
                scenario: ["splash", "login"].contains(evidence.scenario) ? "single" : evidence.scenario,
                language: evidence.language
            )

            if evidence.scenario == "splash" {
                XCTAssertTrue(app.otherElements["splashScreen"].waitForExistence(timeout: 5))
                let loading = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS %@", isEnglish ? "Loading" : "Cargando"))
                    .firstMatch
                XCTAssertTrue(loading.exists)
            } else if evidence.scenario == "login" {
                let welcome = isEnglish ? "Welcome back" : "Bienvenido de nuevo"
                XCTAssertTrue(app.staticTexts[welcome].waitForExistence(timeout: 5))
            } else {
                signInToFixture(app)
                let screen = app.descendants(matching: .any)[evidence.screen]
                XCTAssertTrue(screen.waitForExistence(timeout: 5), "Missing \(evidence.screen) for \(evidence.language)")
                if evidence.scenario == "multi-institution" {
                    let title = isEnglish ? "Select your institution" : "Selecciona tu institución"
                    XCTAssertTrue(app.staticTexts[title].exists)
                } else if evidence.scenario == "multi-role" {
                    let title = isEnglish ? "Select your portal" : "Selecciona tu espacio"
                    XCTAssertTrue(app.staticTexts[title].exists)
                } else if evidence.scenario == "student" {
                    let tab = isEnglish ? "Assignments" : "Tareas"
                    XCTAssertTrue(app.tabBars.buttons[tab].exists)
                }
            }

            XCTAssertFalse(
                app.descendants(matching: .any)["languagePicker"].exists,
                "Manual language selection must remain in Settings, not \(evidence.name)."
            )
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "I18N-mobile-\(evidence.name)-\(evidence.language)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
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
        let contextMenu = app.buttons["portalContextMenu"]
        XCTAssertTrue(contextMenu.waitForExistence(timeout: 5))
        contextMenu.tap()
        app.buttons["Cerrar sesión"].tap()

        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "La sesión se cerró en este dispositivo")).firstMatch.exists)
    }

    @MainActor
    func testLogoutStorageFailureKeepsPortalVisibleWithRetryAction() throws {
        let app = XCUIApplication()
        launch(app, scenario: "logout-storage-failure")
        signInToFixture(app)
        let contextMenu = app.buttons["portalContextMenu"]
        XCTAssertTrue(contextMenu.waitForExistence(timeout: 5))
        contextMenu.tap()
        app.buttons["Cerrar sesión"].tap()

        let failureBanner = app.otherElements["logoutFailureBanner"]
        XCTAssertTrue(failureBanner.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["logoutFailureMessage"].label.contains("Tu sesión sigue activa"))
        XCTAssertTrue(app.buttons["retryLogoutFailureButton"].exists)
        XCTAssertTrue(app.buttons["portalContextMenu"].exists)
        app.buttons["dismissLogoutFailureButton"].tap()
        XCTAssertFalse(failureBanner.exists)
        XCTAssertTrue(app.buttons["portalContextMenu"].exists)
    }

    @MainActor
    func testLogoutAllExplainsAccessTokenExpiryAndClearsLocalSession() throws {
        let app = XCUIApplication()
        launch(app)
        signInToFixture(app)
        let contextMenu = app.buttons["portalContextMenu"]
        XCTAssertTrue(contextMenu.waitForExistence(timeout: 5))
        contextMenu.tap()
        app.buttons["Cerrar todas las sesiones"].tap()
        XCTAssertTrue(app.alerts["Cerrar todas las sesiones"].waitForExistence(timeout: 2))
        app.alerts.buttons.matching(identifier: "confirmLogoutAllButton").firstMatch.tap()

        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Los tokens de acceso vigentes pueden continuar hasta expirar")).firstMatch.exists)
    }

    @MainActor
    func testMultipleInstitutionsRequireSelectionAndRevalidation() throws {
        let app = XCUIApplication()
        launch(app, scenario: "multi-institution")
        signInToFixture(app)

        XCTAssertTrue(app.scrollViews["institutionSelectionScreen"].waitForExistence(timeout: 5))
        let schoolOption = app.buttons["institutionOption-00000000-0000-0000-0000-000000000003"]
        XCTAssertTrue(schoolOption.exists)
        XCTAssertTrue(schoolOption.label.contains("Institución sintética sur"))
        schoolOption.tap()

        let roleSelector = app.scrollViews["roleSelectionScreen"]
        XCTAssertFalse(roleSelector.exists, "La institución con un único perfil debe continuar directamente al portal.")
        XCTAssertTrue(app.tabBars.buttons["Inicio"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["portalContextMenu"].label.localizedCaseInsensitiveContains("cambiar institución"))
    }

    @MainActor
    func testInstitutionSelectorSupportsAccessibilityTextSizeAndVoiceOverLabel() throws {
        let app = XCUIApplication()
        launch(app, accessibilitySize: true, scenario: "multi-institution")
        signInToFixture(app)

        let screen = app.scrollViews["institutionSelectionScreen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 5))
        let institution = app.buttons["institutionOption-00000000-0000-0000-0000-000000000003"]
        XCTAssertTrue(institution.waitForExistence(timeout: 3))
        XCTAssertEqual(institution.label, "Seleccionar institución: Institución sintética sur")
        screen.swipeUp()
        XCTAssertTrue(institution.isHittable)

        screen.swipeUp()
        let logout = app.buttons["contextLogoutButton"]
        XCTAssertTrue(logout.waitForExistence(timeout: 3))
        XCTAssertEqual(logout.label, "Cerrar sesión")
        XCTAssertTrue(logout.isHittable)
    }

    @MainActor
    func testMultipleRolesPresentAccessibleRoleChoices() throws {
        let app = XCUIApplication()
        launch(app, scenario: "multi-role")
        signInToFixture(app)

        XCTAssertTrue(app.scrollViews["roleSelectionScreen"].waitForExistence(timeout: 5))
        let student = app.buttons["roleOption-STUDENT"]
        let teacher = app.buttons["roleOption-TEACHER"]
        XCTAssertTrue(student.exists)
        XCTAssertTrue(teacher.exists)
        XCTAssertTrue(student.label.contains("estudiante"))
        XCTAssertTrue(student.isHittable)
        student.tap()

        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Tareas"].exists)
    }

    @MainActor
    func testRoleSelectorSupportsAccessibilityTextSizeAndVoiceOverLabels() throws {
        let app = XCUIApplication()
        launch(app, accessibilitySize: true, scenario: "multi-role")
        signInToFixture(app)

        let screen = app.scrollViews["roleSelectionScreen"]
        XCTAssertTrue(screen.waitForExistence(timeout: 5))
        let student = app.buttons["roleOption-STUDENT"]
        let teacher = app.buttons["roleOption-TEACHER"]
        XCTAssertTrue(student.waitForExistence(timeout: 3))
        XCTAssertEqual(student.label, "Abrir portal de estudiante")
        XCTAssertEqual(teacher.label, "Abrir portal de profesor")
        screen.swipeUp()
        XCTAssertTrue(student.isHittable)
        XCTAssertTrue(teacher.isHittable)

        screen.swipeUp()
        let changeInstitution = app.buttons["changeInstitutionButton"]
        let logout = app.buttons["contextLogoutButton"]
        XCTAssertTrue(changeInstitution.waitForExistence(timeout: 3))
        XCTAssertTrue(logout.waitForExistence(timeout: 3))
        XCTAssertTrue(changeInstitution.isHittable)
        XCTAssertTrue(logout.isHittable)
    }

    @MainActor
    func testAdministrativeOnlyFixtureCannotEnterAMobilePortal() throws {
        let app = XCUIApplication()
        launch(app, scenario: "admin-only")
        signInToFixture(app)

        XCTAssertTrue(app.staticTexts["No hay un contexto disponible"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["retryContextButton"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["portalContextMenu"].exists)
    }

    @MainActor
    func testAllMobilePortalShellsExposeNativeRoleTabs() throws {
        let expectedTabs: [(String, [String])] = [
            ("student", ["Inicio", "Horario", "Asignaturas", "Tareas", "Más"]),
            ("guardian", ["Inicio", "Horarios", "Calificaciones", "Asistencia", "Más"]),
            ("single", ["Inicio", "Asignaturas", "Calificaciones", "Asistencia", "Más"])
        ]

        for (scenario, tabTitles) in expectedTabs {
            let app = XCUIApplication()
            launch(app, scenario: scenario)
            signInToFixture(app)
            XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 5))
            for title in tabTitles {
                XCTAssertTrue(app.tabBars.buttons[title].exists, "Missing \(title) for fixture \(scenario)")
            }
            app.terminate()
        }
    }

    @MainActor
    func testMOB13VisualEvidenceLight() throws {
        captureMOB13VisualEvidence(appearance: "light")
    }

    @MainActor
    func testMOB13VisualEvidenceDark() throws {
        captureMOB13VisualEvidence(appearance: "dark")
    }

    @MainActor
    func testMOB13UpdatedSelectorsEvidenceLight() throws {
        captureMOB13SelectorVisualEvidence(appearance: "light")
    }

    @MainActor
    func testMOB13UpdatedSelectorsEvidenceDark() throws {
        captureMOB13SelectorVisualEvidence(appearance: "dark")
    }

    @MainActor
    private func captureMOB13VisualEvidence(appearance: String) {
        let evidenceScenarios: [(scenario: String, screen: String, name: String)] = [
            ("multi-institution", "institutionSelectionScreen", "institution-selector"),
            ("multi-role", "roleSelectionScreen", "role-selector"),
            ("student", "portalShell-STUDENT", "student-portal"),
            ("guardian", "portalShell-GUARDIAN", "guardian-portal"),
            ("single", "portalShell-TEACHER", "teacher-portal")
        ]

        for evidence in evidenceScenarios {
            let app = XCUIApplication()
            launch(app, scenario: evidence.scenario)
            signInToFixture(app)

            let screen = app.descendants(matching: .any)[evidence.screen]
            XCTAssertTrue(screen.waitForExistence(timeout: 5), "Missing \(evidence.screen) in \(appearance)")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "MOB.1.3-\(evidence.name)-\(appearance)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
    }

    @MainActor
    private func captureMOB13SelectorVisualEvidence(appearance: String) {
        let evidenceScenarios: [(scenario: String, screen: String, name: String)] = [
            ("multi-institution", "institutionSelectionScreen", "institution-selector"),
            ("multi-role", "roleSelectionScreen", "role-selector")
        ]

        for evidence in evidenceScenarios {
            let app = XCUIApplication()
            launch(app, scenario: evidence.scenario)
            signInToFixture(app)

            let screen = app.descendants(matching: .any)[evidence.screen]
            XCTAssertTrue(screen.waitForExistence(timeout: 5), "Missing \(evidence.screen) in \(appearance)")
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "MOB.1.3-updated-\(evidence.name)-\(appearance)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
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
        let reachedPortal = app.buttons["portalContextMenu"].waitForExistence(timeout: 5)
        let reachedInstitutionChoice = app.scrollViews["institutionSelectionScreen"].waitForExistence(timeout: 5)
        let reachedRoleChoice = app.scrollViews["roleSelectionScreen"].waitForExistence(timeout: 5)
        let reachedNoContext = app.staticTexts["No hay un contexto disponible"].waitForExistence(timeout: 5)
        XCTAssertTrue(reachedPortal || reachedInstitutionChoice || reachedRoleChoice || reachedNoContext)
    }

    @MainActor
    private func launch(
        _ app: XCUIApplication,
        holdSplash: Bool = false,
        accessibilitySize: Bool = false,
        scenario: String = "single",
        language: String? = nil
    ) {
        app.launchArguments = ["--ui-test-auth-fixture", "--ui-test-context-\(scenario)"]
        if let language {
            let locale = language == "en" ? "en_US" : "es_CO"
            app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        }
        if accessibilitySize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        if holdSplash {
            app.launchArguments.append("--lumino-hold-splash")
        }
        app.launch()
    }

}
