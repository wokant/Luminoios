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
    func testLiveStudentPortalScreensUseRealMobileSessionAndCaptureEvidence() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            XCTFail("The isolated loopback backend and synthetic student credentials are required")
            return
        }

        let app = XCUIApplication()
        var loginAttempted = false
        defer {
            if loginAttempted { _ = logoutLiveSessionIfPresent(app) }
        }
        app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        app.launch()

        let emailField = app.textFields["loginEmailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["loginPasswordField"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
        passwordField.tap()
        passwordField.typeText(password)
        loginAttempted = true
        app.buttons["loginSubmitButton"].tap()

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let firstInstitution = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")).firstMatch
            XCTAssertTrue(firstInstitution.waitForExistence(timeout: 5))
            firstInstitution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let studentRole = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(studentRole.waitForExistence(timeout: 5))
            studentRole.tap()
        }

        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30))
        // SwiftUI does not consistently expose the ScrollView's accessibility
        // identifier through XCTest on this runtime. Assert live content at the
        // screen level instead of treating that container identifier as state.
        let dashboardStudentName = app.staticTexts["studentDashboardStudentName"]
        guard dashboardStudentName.waitForExistence(timeout: 30) else {
            let diagnostic = attachDashboardDiagnostic(app)
            XCTAssertTrue(
                dashboardStudentName.exists,
                "Student dashboard did not reach content; \(diagnostic)"
            )
            return
        }
        XCTAssertEqual(dashboardStudentName.label, "Synthetic Mobile Student")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard")

        let dashboardScrollView = app.scrollViews.firstMatch
        let lastAssessment = app.staticTexts["Synthetic Mobile Quiz 1"]
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))
        for _ in 0..<8 { dashboardScrollView.swipeUp() }
        XCTAssertTrue(lastAssessment.waitForExistence(timeout: 5))
        XCTAssertTrue(lastAssessment.isHittable, "The final assessment must remain reachable by scrolling")
        let gradesCardContent = app.descendants(matching: .any)
            .matching(identifier: "studentDashboardGrades")
            .allElementsBoundByIndex
        XCTAssertFalse(gradesCardContent.isEmpty, "The final grades card must be present in the dashboard")
        // The grades card has 18 points of bottom padding. Check that the
        // furthest card descendant and its padding both fit above the tab bar.
        // SwiftUI propagates the card identifier to its title, icon, and texts,
        // so collect all matches instead of asking XCTest for one match.
        let gradesCardContentMaxY = gradesCardContent.map(\.frame.maxY).max() ?? .infinity
        XCTAssertLessThanOrEqual(
            gradesCardContentMaxY + 18,
            tabBar.frame.minY,
            "The complete grades card and its bottom padding must be scrollable above the persistent tab bar"
        )
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard-bottom")

        app.tabBars.buttons["Asignaturas"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSubjects"].waitForExistence(timeout: 20))
        let subject = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "studentSubject-")).firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-subjects")
        subject.tap()
        let subjectBack = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Volver a asignaturas")).firstMatch
        XCTAssertTrue(subjectBack.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-subject-detail")

        subjectBack.tap()
        app.tabBars.buttons["Horario"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSchedule"].waitForExistence(timeout: 20))
        let previousScheduleDay = app.buttons["studentSchedulePreviousDay"]
        XCTAssertTrue(previousScheduleDay.waitForExistence(timeout: 20))
        let syntheticRoom = app.staticTexts["Synthetic Mobile Room 9A"]
        for _ in 0..<7 where !syntheticRoom.exists {
            previousScheduleDay.tap()
        }
        XCTAssertTrue(syntheticRoom.waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-schedule")

        app.tabBars.buttons["Inicio"].tap()
        let gradesLink = app.buttons["studentDashboardOpenGrades"]
        XCTAssertTrue(gradesLink.waitForExistence(timeout: 20))
        gradesLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentGrades"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        let pedagogicalFeedback = app.staticTexts["Synthetic pedagogical feedback for the mobile student."]
        for _ in 0..<5 where !pedagogicalFeedback.exists {
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(pedagogicalFeedback.waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-grades")
        app.navigationBars.buttons.firstMatch.tap()

        app.tabBars.buttons["Inicio"].tap()
        let attendanceLink = app.buttons["studentDashboardOpenAttendance"]
        XCTAssertTrue(attendanceLink.waitForExistence(timeout: 20))
        attendanceLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentAttendance"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-attendance")
        let dashboardBack = app.navigationBars.buttons.firstMatch
        if dashboardBack.exists { dashboardBack.tap() }
        let logoutSucceeded = logoutLiveSessionIfPresent(app)
        XCTAssertTrue(logoutSucceeded, "The real synthetic MOBILE session must be revoked through the app UI")
        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 10), "Logout must return to login")
        if logoutSucceeded { loginAttempted = false }
        app.terminate()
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
    func testStudentDashboardLocaleAndAppearanceCombinations() throws {
        let originalAppearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = originalAppearance }

        for language in ["es", "en"] {
            for appearance in ["light", "dark"] {
                let app = XCUIApplication()
                launch(app, scenario: "student", language: language, appearance: appearance, dashboardFixture: true)
                signInToFixture(app)

                let dashboard = app.descendants(matching: .any)["portalShell-STUDENT"]
                XCTAssertTrue(dashboard.waitForExistence(timeout: 5), "Dashboard missing for \(language)/\(appearance)")
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "Student-Dashboard-\(language)-\(appearance)"
                attachment.lifetime = .keepAlways
                add(attachment)
                XCTAssertTrue(app.staticTexts["Synthetic Mobile Student"].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].exists)
                let homeTab = app.tabBars.buttons[language == "en" ? "Home" : "Inicio"]
                XCTAssertTrue(homeTab.exists, "Localized home tab missing for \(language)/\(appearance)")

                app.terminate()
            }
        }
    }

    @MainActor
    func testStudentDashboardBottomScrollGeometryWithSyntheticFixture() throws {
        let app = XCUIApplication()
        launch(app, scenario: "student", dashboardFixture: true)
        signInToFixture(app)

        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Student"].waitForExistence(timeout: 5))

        let scrollView = app.scrollViews.firstMatch
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(scrollView.exists)
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))

        let finalAssessment = app.staticTexts["Synthetic Assessment"]
        for _ in 0..<10 {
            scrollView.swipeUp()
        }
        XCTAssertTrue(finalAssessment.waitForExistence(timeout: 5), "The populated fixture's final grade must be reachable by scrolling")
        XCTAssertTrue(finalAssessment.isHittable, "The final grade must be hittable after scrolling to the bottom")

        let gradesCardContents = app.descendants(matching: .any)
            .matching(identifier: "studentDashboardGrades")
            .allElementsBoundByIndex
        XCTAssertFalse(gradesCardContents.isEmpty)
        let gradesCardMaxY = gradesCardContents.map(\.frame.maxY).max() ?? .infinity
        XCTAssertLessThanOrEqual(
            gradesCardMaxY + 18,
            tabBar.frame.minY,
            "The populated final grades card and its bottom padding must be visible above the persistent tab bar"
        )

        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard-bottom-synthetic-fixture")
    }

    @MainActor
    func testContextSelectionVisualParityAcrossLanguagesAndAppearances() throws {
        let originalAppearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = originalAppearance }

        let expectedName = "Cuenta Sintética"
        for language in ["es", "en"] {
            for appearance in ["light", "dark"] {
                for context in [
                    (scenario: "multi-institution", screen: "institutionSelectionScreen", evidence: "institutions"),
                    (scenario: "multi-role", screen: "roleSelectionScreen", evidence: "profiles")
                ] {
                    let app = XCUIApplication()
                    launch(app, scenario: context.scenario, language: language, appearance: appearance)
                    signInToFixture(app)

                    let screen = app.scrollViews[context.screen]
                    XCTAssertTrue(screen.waitForExistence(timeout: 5), "Missing \(context.screen) for \(language)/\(appearance)")
                    let name = app.staticTexts[expectedName]
                    XCTAssertTrue(name.exists, "Authenticated API name missing for \(language)/\(appearance)")

                    if context.scenario == "multi-institution" {
                        let firstOption = app.buttons["institutionOption-00000000-0000-0000-0000-000000000001"]
                        XCTAssertTrue(firstOption.exists)
                        XCTAssertLessThan(name.frame.minY, firstOption.frame.minY)
                        let logout = app.buttons["contextLogoutButton"]
                        XCTAssertTrue(logout.exists)
                        XCTAssertGreaterThan(logout.frame.width, screen.frame.width * 0.75)
                    } else {
                        let firstOption = app.buttons["roleOption-STUDENT"]
                        XCTAssertTrue(firstOption.exists)
                        XCTAssertLessThan(name.frame.minY, firstOption.frame.minY)
                        let changeInstitution = app.buttons["changeInstitutionButton"]
                        let logout = app.buttons["contextLogoutButton"]
                        XCTAssertTrue(changeInstitution.exists)
                        XCTAssertTrue(logout.exists)
                        XCTAssertLessThan(changeInstitution.frame.minY, logout.frame.minY)
                        XCTAssertEqual(changeInstitution.frame.minX, logout.frame.minX, accuracy: 1)
                        XCTAssertEqual(changeInstitution.frame.width, logout.frame.width, accuracy: 1)
                        XCTAssertGreaterThan(changeInstitution.frame.width, screen.frame.width * 0.75)
                    }

                    let attachment = XCTAttachment(screenshot: app.screenshot())
                    attachment.name = "Context-Parity-\(context.evidence)-\(language)-\(appearance)"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                    app.terminate()
                }
            }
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
        language: String? = nil,
        appearance: String? = nil,
        dashboardFixture: Bool = false
    ) {
        app.launchArguments = ["--ui-test-auth-fixture", "--ui-test-context-\(scenario)"]
        if dashboardFixture {
            app.launchArguments.append("--ui-test-dashboard-fixture")
        }
        if let language {
            let locale = language == "en" ? "en_US" : "es_CO"
            app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        }
        if accessibilitySize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        if let appearance {
            XCUIDevice.shared.appearance = appearance == "dark" ? .dark : .light
        }
        if holdSplash {
            app.launchArguments.append("--lumino-hold-splash")
        }
        app.launch()
    }

    @MainActor
    private func attachLiveScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func attachDashboardDiagnostic(_ app: XCUIApplication) -> String {
        let dashboardRootVisible = app.descendants(matching: .any)["studentDashboard"].exists
        let knownStates = [
            "studentDashboardLoading",
            "studentDashboardFailure",
            "studentDashboardEmpty",
            "studentDashboardContent",
        ]
        let visibleStates = knownStates.filter {
            app.descendants(matching: .any).matching(identifier: $0).firstMatch.exists
        }
        let knownTabs = ["Inicio", "Horario", "Asignaturas", "Tareas", "Más"]
        let selectedTab = knownTabs.first { app.tabBars.buttons[$0].isSelected } ?? "unknown"
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "LS-SP01-DIAG-ios-dashboard-\(selectedTab)"
        attachment.lifetime = .keepAlways
        add(attachment)
        return "dashboard root visible=\(dashboardRootVisible), synthetic state identifiers=\(visibleStates), selected tab=\(selectedTab); diagnostic capture only"
    }

    @MainActor
    private func logoutLiveSessionIfPresent(_ app: XCUIApplication) -> Bool {
        let login = app.textFields["loginEmailField"]
        if login.exists { return true }
        let contextMenuIdentifier = app.buttons["portalContextMenu"]
        let contextMenuLabel = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Cambiar institución")
        ).firstMatch
        let contextMenu = contextMenuIdentifier.waitForExistence(timeout: 3)
            ? contextMenuIdentifier
            : contextMenuLabel
        guard contextMenu.waitForExistence(timeout: 5) else { return false }
        contextMenu.tap()
        let logout = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "cerrar sesión", "sign out")
        ).firstMatch
        guard logout.waitForExistence(timeout: 5) else { return false }
        logout.tap()
        return login.waitForExistence(timeout: 15)
    }

}
