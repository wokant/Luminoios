import Foundation
import Network
import XCTest

final class LuminoStudyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSimulatorControlCenterWiFiAccessibilityProbeWithoutMutation() throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var controlCenterOpened = false
        defer {
            if controlCenterOpened {
                let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
                let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20))
                bottom.press(forDuration: 0.1, thenDragTo: top)
            }
        }

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.waitForExistence(timeout: 5))
        let statusBar = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.01))
        let controlCenterBody = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.58))
        statusBar.press(forDuration: 0.1, thenDragTo: controlCenterBody)
        controlCenterOpened = true

        let wifiAccessibilityElement = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Wi")
        ).firstMatch
        _ = wifiAccessibilityElement.waitForExistence(timeout: 5)

        let normalize = { (value: String) -> String in
            value.lowercased()
                .replacingOccurrences(of: "‑", with: "-")
                .replacingOccurrences(of: "–", with: "-")
                .replacingOccurrences(of: "−", with: "-")
        }
        let wifiButtons = springboard.buttons.allElementsBoundByIndex.filter {
            normalize("\($0.identifier) \($0.label)").contains("wi-fi")
        }
        let wifiSwitches = springboard.switches.allElementsBoundByIndex.filter {
            normalize("\($0.identifier) \($0.label)").contains("wi-fi")
        }
        let wifiControls = wifiButtons + wifiSwitches
        let stateReadings = wifiControls.map { control -> String in
            let value = normalize(control.value as? String ?? "")
            let label = normalize(control.label)
            if ["1", "on", "true", "connected"].contains(value) { return "ON" }
            if ["0", "off", "false", "disconnected"].contains(value) { return "OFF" }
            if label.contains("not connected") || label.contains("disconnected") || label.contains("wifi off") {
                return "OFF"
            }
            if label.contains("connected") || label.contains("wifi on") { return "ON" }
            if control.isSelected { return "SELECTED_STATE_ONLY" }
            return "UNKNOWN"
        }
        let report: [String: Any] = [
            "probe": "Control Center accessibility; read-only",
            "controlCenterOpenedBy": "top-right edge swipe",
            "wifiActionableControlCount": wifiControls.count,
            "wifiButtonCount": wifiButtons.count,
            "wifiSwitchCount": wifiSwitches.count,
            "wifiStateReadings": stateReadings,
            "rawLabelsPersisted": false,
            "rawValuesPersisted": false,
            "controlsTapped": false,
        ]
        let attachment = XCTAttachment(string: String(data: try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]), encoding: .utf8) ?? "{}")
        attachment.name = "LS-SP02-05 Control Center Wi-Fi probe (sanitized)"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertEqual(wifiControls.count, 1, "Control Center must expose exactly one accessible Wi-Fi button or switch")
        XCTAssertNotEqual(stateReadings.first, "UNKNOWN", "Wi-Fi state must be explicitly readable; no state was changed")
        XCTAssertNotEqual(stateReadings.first, "SELECTED_STATE_ONLY", "Selection alone does not establish network availability")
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
    func testLiveStudentOfflineColdStartRequiresOnlineValidation() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The run-owned loopback student Backend is required")
        }
        let suiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())"
        let app = try launchLiveAttendanceStudent(
            offlineGrantSuiteName: suiteName,
            additionalLaunchArguments: [
                "--ui-test-expire-offline-lease-on-background",
                "--ui-test-delay-foreground-maintenance",
            ]
        )
        defer {
            if app.state == .runningForeground { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        XCTAssertTrue(app.staticTexts["Synthetic Mobile Student"].exists, "The online-authenticated process must load its synthetic student before relaunch")

        let scheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10))
        scheduleTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSchedule"].waitForExistence(timeout: 15))
        let previousScheduleDay = app.buttons["studentSchedulePreviousDay"]
        XCTAssertTrue(previousScheduleDay.waitForExistence(timeout: 5))
        let scheduledSubject = app.staticTexts["Synthetic Mobile Mathematics"]
        for _ in 0..<7 where !scheduledSubject.exists { previousScheduleDay.tap() }
        XCTAssertTrue(scheduledSubject.waitForExistence(timeout: 20), "The signed synthetic Monday schedule must be loaded before the cold-start check")

        let subjectsTab = app.tabBars.buttons["Asignaturas"]
        XCTAssertTrue(subjectsTab.waitForExistence(timeout: 5))
        subjectsTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSubjects"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 10), "A valid grant must remain available after the app returns to foreground")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: false)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10), "The test process must enter background before simulating OS suspension")
        let foregroundStartedAt = Date()
        app.activate()
        XCTAssertTrue(
            app.staticTexts["Necesitas conexión a internet"].waitForExistence(timeout: 3),
            "An expired process lease must hide the portal before delayed foreground maintenance completes"
        )
        XCTAssertLessThan(Date().timeIntervalSince(foregroundStartedAt), 6)
        XCTAssertFalse(app.buttons["portalContextMenu"].exists)
        XCTAssertFalse(app.staticTexts["Synthetic Mobile Student"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["studentDashboard"].exists)
        attachLiveScreenshot(app, name: "LS-SP02-ios-expired-lease-hidden-before-foreground-maintenance")

        app.terminate()
        XCTAssertEqual(app.state, .notRunning, "The app must be fully terminated before the ONLINE-FIRST startup check")
        app.launch()

        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Necesitas conexión a internet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Para proteger tu información académica, necesitamos verificar nuevamente tu acceso"].exists)
        let retryButton = app.buttons["Reintentar conexión"]
        XCTAssertTrue(retryButton.waitForExistence(timeout: 5), "The login screen must expose a retry control while online session validation is required")
        XCTAssertFalse(app.buttons["portalContextMenu"].exists, "A new process must not restore portal context offline")
        XCTAssertFalse(app.staticTexts["Synthetic Mobile Student"].exists, "Academic/profile information must remain hidden until session validation succeeds")
        XCTAssertFalse(app.staticTexts["Synthetic Mobile Mathematics"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["studentSchedule"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["studentSubjects"].exists)
        attachLiveScreenshot(app, name: "LS-SP02-ios-online-first-cold-start-gated")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: true)
        retryButton.tap()
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30), "Restoring Backend connectivity and retrying must revalidate session/context online")
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Student"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP02-ios-online-first-cold-start-revalidated")
    }

    @MainActor
    func testLiveStudentGradesPeriodSelectionFiltersAndCapturesEvidence() throws {
        let app = try launchLiveGradesStudent()
        defer { _ = logoutLiveSessionIfPresent(app) }

        openGrades(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["4,5 / 5"].exists)
        XCTAssertTrue(app.staticTexts["Synthetic pedagogical feedback for the mobile student."].exists)

        let periodPicker = app.descendants(matching: .any)["studentGradesPeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["4,5 / 5"].exists)
        XCTAssertTrue(app.staticTexts["Synthetic pedagogical feedback for the mobile student."].exists)
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-grades-period-filtered")
    }

    @MainActor
    func testLiveStudentGradesEncryptedSnapshotFallsBackDuringAuthorizedSession() async throws {
        try await runGradesOfflineWithinActiveProcess(staleSnapshot: false)
    }

    @MainActor
    func testLiveStudentGradesStaleSnapshotIsVisibleDuringAuthorizedSession() async throws {
        try await runGradesOfflineWithinActiveProcess(staleSnapshot: true)
    }

    @MainActor
    func testLiveStudentDashboardPartialSnapshotFallsBackDuringAuthorizedSessionAndRefreshes() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The run-owned loopback Dashboard Backend is required")
        }
        let suiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())"
        let app = try launchLiveAttendanceStudent(offlineGrantSuiteName: suiteName)
        defer {
            if app.state == .runningForeground { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let studentName = app.staticTexts["studentDashboardStudentName"]
        XCTAssertTrue(studentName.waitForExistence(timeout: 20), "The live Dashboard must load before its partial encrypted snapshot is inspected")
        let status = app.descendants(matching: .any)["dashboardOfflineSnapshotStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "A verified Dashboard grant should save the allowlisted snapshot")
        XCTAssertTrue(status.label.contains("Guardado para consulta sin conexión") || status.label.contains("Saved for offline use"))
        attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-online-stored")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: false)
        let dashboardScroll = app.scrollViews["studentDashboard"]
        XCTAssertTrue(dashboardScroll.waitForExistence(timeout: 5))
        let offlineRefreshStart = dashboardScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let offlineRefreshEnd = dashboardScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        offlineRefreshStart.press(forDuration: 0.1, thenDragTo: offlineRefreshEnd)
        XCTAssertTrue(status.waitForExistence(timeout: 10), "The active authorized session must fall back to its encrypted partial snapshot")
        XCTAssertTrue(status.label.contains("Información almacenada") || status.label.contains("Stored information"))
        XCTAssertFalse(app.staticTexts["studentDashboardStudentName"].exists, "Profile identifiers are excluded from Dashboard snapshots")
        XCTAssertFalse(app.staticTexts["studentDashboardInstitution"].exists, "Institution profile data is excluded from Dashboard snapshots")
        XCTAssertTrue(app.otherElements["studentDashboardOfflineUnavailable"].exists || app.staticTexts["Información no disponible sin conexión"].exists)
        XCTAssertFalse(app.staticTexts["Private task title"].exists)
        XCTAssertFalse(app.staticTexts["Private event title"].exists)
        attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-offline-active-session")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: true)
        let onlineRefreshStart = dashboardScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let onlineRefreshEnd = dashboardScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        onlineRefreshStart.press(forDuration: 0.1, thenDragTo: onlineRefreshEnd)
        XCTAssertTrue(studentName.waitForExistence(timeout: 20), "Successful session revalidation should restore the online Dashboard")
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("Guardado para consulta sin conexión") || status.label.contains("Saved for offline use"))
        attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-reconnected")
    }

    @MainActor
    func testLiveStudentDashboardStaleSnapshotAppearsAfterOfflineRefresh() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The run-owned loopback Dashboard Backend is required")
        }
        let suiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())"
        let app = try launchLiveAttendanceStudent(offlineGrantSuiteName: suiteName, staleDashboardSnapshot: true)
        defer {
            if app.state == .runningForeground { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let studentName = app.staticTexts["studentDashboardStudentName"]
        XCTAssertTrue(studentName.waitForExistence(timeout: 20), "The live Dashboard must save its authorized partial snapshot before the offline read")
        let status = app.staticTexts["dashboardOfflineSnapshotStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("Guardado para consulta sin conexión") || status.label.contains("Saved for offline use"))
        attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-online-stored-before-stale-read")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: false)
        let refresh = app.buttons["debugDashboardRefreshTrigger"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 5), "The DEBUG-only trigger invokes the same refreshDashboard handler as pull-to-refresh")
        refresh.tap()

        XCTAssertTrue(status.waitForExistence(timeout: 15), "The failed online refresh should fall back to the authorized encrypted Dashboard snapshot")
        XCTAssertTrue(status.label.contains("Información almacenada") && status.label.contains("desactualizada"), "A snapshot beyond the 15-minute freshness window must be identified as stale")
        XCTAssertTrue(app.staticTexts["Synthetic School Year 2026"].exists, "Allowlisted partial Dashboard content remains visible while stale")
        XCTAssertFalse(app.staticTexts["studentDashboardStudentName"].exists, "Profile identifiers remain excluded from offline snapshots")
        XCTAssertFalse(app.staticTexts["Private task title"].exists)
        XCTAssertFalse(app.staticTexts["Private event title"].exists)
        attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-stale-offline-refresh")
    }

    @MainActor
    func testLiveStudentAttendanceEncryptedSnapshotFallsBackDuringAuthorizedSession() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The isolated synthetic Attendance Backend and student credentials are required")
        }

        let suiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())"
        let app = XCUIApplication()
        func configureLaunch() {
            app.launchArguments = ["--ui-test-offline-signed-grant"]
            app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
            app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
            app.launchEnvironment["LUMINO_UI_TEST_CONTEXT_SUITE"] = suiteName
        }
        defer {
            if app.state == .runningForeground { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        configureLaunch()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        app.launch()
        let emailField = app.textFields["loginEmailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["loginPasswordField"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["loginSubmitButton"].tap()

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let institution = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")).firstMatch
            XCTAssertTrue(institution.waitForExistence(timeout: 5))
            institution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let student = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(student.waitForExistence(timeout: 5))
            student.tap()
        }
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30))

        let attendanceLink = app.buttons["studentDashboardOpenAttendance"]
        XCTAssertTrue(attendanceLink.waitForExistence(timeout: 20))
        attendanceLink.tap()
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        let periodPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Attendance Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-online-selected-period")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: false)
        let attendanceScroll = app.scrollViews["studentAttendance"]
        XCTAssertTrue(attendanceScroll.waitForExistence(timeout: 5))
        let offlineRefreshStart = attendanceScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let offlineRefreshEnd = attendanceScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        offlineRefreshStart.press(forDuration: 0.1, thenDragTo: offlineRefreshEnd)
        XCTAssertTrue(app.descendants(matching: .any)["studentAttendance"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 15))
        let offlineStatus = app.descendants(matching: .any)["studentAttendanceOfflineStatus"]
        let storedInformation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Información almacenada")).firstMatch
        XCTAssertTrue(offlineStatus.exists || storedInformation.exists)
        XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)
        XCTAssertFalse(app.staticTexts["Synthetic attendance note."].exists, "Notes are excluded from offline Attendance snapshots")
        XCTAssertFalse(app.staticTexts["Synthetic Attendance Teacher"].exists, "Teacher data is excluded from offline Attendance snapshots")
        let dateLabels = app.staticTexts.matching(identifier: "studentAttendanceDate").allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(dateLabels.contains { $0.localizedCaseInsensitiveContains("2 dic") || $0.localizedCaseInsensitiveContains("Dec 2") })
        let restoredPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(restoredPicker.label.contains("Synthetic Attendance Period 1"), "The authorized cached period must be restored")
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-offline-active-session")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: true)
        let onlineRefreshStart = attendanceScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let onlineRefreshEnd = attendanceScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        onlineRefreshStart.press(forDuration: 0.1, thenDragTo: onlineRefreshEnd)
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        let attendanceBack = app.navigationBars.buttons.firstMatch
        if attendanceBack.exists { attendanceBack.tap() }
        XCTAssertTrue(app.buttons["portalContextMenu"].exists, "Online recovery must preserve the active student portal context")
        XCTAssertFalse(offlineStatus.exists, "A successful online response replaces the offline presentation")
    }

    @MainActor
    func testLiveStudentAttendanceRetryAfterServiceUnavailable() throws {
        let app = try launchLiveAttendanceStudent()
        defer { _ = logoutLiveSessionIfPresent(app) }

        openAttendance(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        let periodPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Attendance Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()
        XCTAssertTrue(periodPicker.label.contains("Synthetic Attendance Period 1"), "The selected period must be visible before the controlled 503")
        XCTAssertTrue(periodPicker.exists, "The selected period must remain visible while its filtered request is in flight")
        let loadingIndicator = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Actualizando asistencia")).firstMatch
        XCTAssertTrue(loadingIndicator.waitForExistence(timeout: 3), "The filtered Attendance request must display its loading state")
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-loading-period-selected")

        let retry = app.buttons.matching(NSPredicate(format: "label CONTAINS[cd] %@", "Reintentar")).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 20), "The filtered HTTP 503 without an exact cached snapshot must expose a recoverable Attendance error")
        let selectedPeriodInError = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Synthetic Attendance Period 1")
        ).firstMatch
        XCTAssertTrue(selectedPeriodInError.waitForExistence(timeout: 5), "The selected period must remain visible in the error state")
        XCTAssertTrue(selectedPeriodInError.label.contains("Synthetic Attendance Period 1"))
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-http-503")
        retry.tap()

        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        XCTAssertTrue(periodPicker.label.contains("Synthetic Attendance Period 1"), "The selected period must remain visible while Retry is loading")
        XCTAssertTrue(loadingIndicator.waitForExistence(timeout: 3), "Retry must display the loading state while repeating the same filter")
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-retry-loading-period-selected")
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        XCTAssertTrue(periodPicker.label.contains("Synthetic Attendance Period 1"), "Recovery must retain the same selected period")
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-recovered-after-retry")
    }

    @MainActor
    func testLiveStudentAttendance401BlocksCachedSnapshotAfterRefresh() throws {
        let suiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())"
        let app = try launchLiveAttendanceStudent(offlineGrantSuiteName: suiteName)
        defer {
            _ = logoutLiveSessionIfPresent(app)
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        openAttendance(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20), "The first online response must create the authorized Attendance snapshot")
        XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)

        let periodPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        app.buttons["Synthetic Attendance Period 1"].tap()
        XCTAssertTrue(app.staticTexts["Bienvenido de nuevo"].waitForExistence(timeout: 30), "A repeated 401 after a real refresh must return to Login")
        XCTAssertFalse(app.staticTexts["Synthetic Attendance Mathematics"].exists, "Unauthorized Attendance must not fall back to the encrypted snapshot")
        XCTAssertFalse(app.buttons["portalContextMenu"].exists)
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-401-cache-blocked")
    }

    @MainActor
    func testLiveStudentAttendance403BlocksCachedSnapshot() throws {
        let app = try launchLiveAttendanceStudent(offlineGrantSuiteName: "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())")
        defer { _ = logoutLiveSessionIfPresent(app) }

        openAttendance(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20), "The first online response must create the authorized Attendance snapshot")

        let periodPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        app.buttons["Synthetic Attendance Period 1"].tap()
        XCTAssertTrue(app.staticTexts["No tienes acceso a esta institución."].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Synthetic Attendance Mathematics"].exists, "A 403 must invalidate and block the affected cached partition")
        attachLiveScreenshot(app, name: "LS-SP02-08-ios-attendance-403-cache-blocked")
    }

    @MainActor
    private func runGradesOfflineWithinActiveProcess(staleSnapshot: Bool) async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              let parsedURL = URL(string: baseURL), parsedURL.host == "127.0.0.1",
              let runID = environment["LUMINO_UI_TEST_RUN_ID"], runID.count == 32 else {
            throw XCTSkip("The run-owned loopback Grades backend, synthetic credentials, and run identity are required")
        }
        let formattedRunID = "\(runID.prefix(8))-\(runID.dropFirst(8).prefix(4))-\(runID.dropFirst(12).prefix(4))-\(runID.dropFirst(16).prefix(4))-\(runID.suffix(12))"
        let suiteUUID = try XCTUnwrap(UUID(uuidString: formattedRunID))

        let suiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(suiteUUID.uuidString.lowercased())"
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-offline-signed-grant"]
        if staleSnapshot || environment["LUMINO_UI_TEST_STALE_GRADES"] == "1" {
            app.launchArguments.append("--ui-test-stale-grades-clock")
        }
        app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        app.launchEnvironment["LUMINO_UI_TEST_CONTEXT_SUITE"] = suiteName
        app.launchEnvironment["LUMINO_UI_TEST_RUN_ID"] = runID

        defer {
            app.terminate()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        app.launch()

        let emailField = app.textFields["loginEmailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["loginPasswordField"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["loginSubmitButton"].tap()

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let institution = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")).firstMatch
            XCTAssertTrue(institution.waitForExistence(timeout: 5))
            institution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let student = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(student.waitForExistence(timeout: 5))
            student.tap()
        }
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30))

        openGrades(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["4,5 / 5"].exists)
        let periodPicker = app.descendants(matching: .any)["studentGradesPeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP02-07-ios-grades-online-before-offline")

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: false)
        let gradesScroll = app.scrollViews["studentGrades"]
        XCTAssertTrue(gradesScroll.waitForExistence(timeout: 5))
        let refreshStart = gradesScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let refreshEnd = gradesScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        refreshStart.press(forDuration: 0.1, thenDragTo: refreshEnd)
        XCTAssertTrue(app.descendants(matching: .any)["studentGrades"].waitForExistence(timeout: 20))
        let offlineStatus = app.descendants(matching: .any)["studentGradesOfflineStatus"]
        XCTAssertTrue(offlineStatus.waitForExistence(timeout: 10))
        let expectsStaleSnapshot = staleSnapshot || environment["LUMINO_UI_TEST_STALE_GRADES"] == "1"
        if expectsStaleSnapshot {
            XCTAssertTrue(offlineStatus.label.contains("Desactualizada"), "A Grade snapshot older than the 15-minute freshness interval must be labeled out of date")
        } else {
            XCTAssertTrue(offlineStatus.label.contains("Actualizada"), "A freshly downloaded Grade snapshot must be labeled up to date")
        }
        XCTAssertTrue(app.staticTexts["Synthetic Period 1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["4,5 / 5"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Synthetic Mobile Mathematics")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Evaluación"].exists, "Offline Grades must use the approved generic assessment label")
        XCTAssertFalse(app.staticTexts["Synthetic Mobile Quiz 1"].exists, "Offline Grades must not expose the excluded free-text assessment name")
        XCTAssertFalse(app.staticTexts["Synthetic pedagogical feedback for the mobile student."].exists, "Offline Grades must not expose excluded comments")
        XCTAssertFalse(app.staticTexts["Synthetic Grades Teacher"].exists, "Offline Grades must not expose teacher identity")
        attachLiveScreenshot(
            app,
            name: expectsStaleSnapshot
                ? "LS-SP02-07-ios-grades-offline-stale-active-session"
                : "LS-SP02-07-ios-grades-offline-active-session"
        )

        try await setSyntheticProxyAvailability(baseURL: baseURL, available: true)
        let reconnectStart = gradesScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
        let reconnectEnd = gradesScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        reconnectStart.press(forDuration: 0.1, thenDragTo: reconnectEnd)
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20), "Online refresh must restore the normal Grade response")
        XCTAssertFalse(offlineStatus.exists, "Successful online data must replace the snapshot presentation")
        let gradesBack = app.navigationBars.buttons.firstMatch
        if gradesBack.exists { gradesBack.tap() }
        XCTAssertTrue(logoutLiveSessionIfPresent(app), "The online session must be cleanly invalidated after offline assertions")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 20), "A second cold start after logout must not restore the signed Grades snapshot")
        XCTAssertFalse(app.buttons["portalContextMenu"].exists, "No student context may remain accessible after offline logout")
    }

    @MainActor
    func testLiveStudentGrades401BlocksCachedSnapshotDuringRefresh() throws {
        let app = try launchLiveGradesStudent()
        defer { _ = logoutLiveSessionIfPresent(app) }

        openGrades(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20), "The first online response must create an authorized Grade snapshot")
        XCTAssertTrue(app.staticTexts["4,5 / 5"].exists)

        let periodPicker = app.descendants(matching: .any)["studentGradesPeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()

        let loading = app.staticTexts["Cargando calificaciones…"]
        XCTAssertTrue(loading.waitForExistence(timeout: 5), "The 401-triggered refresh must keep Grades in a loading state")
        XCTAssertFalse(app.staticTexts["4,5 / 5"].exists, "The cached Grade must not be shown while session authorization is being revalidated")
        attachLiveScreenshot(app, name: "LS-SP02-07-ios-grades-401-refresh-pending")

        XCTAssertTrue(app.staticTexts["Bienvenido de nuevo"].waitForExistence(timeout: 30), "A repeated 401 after real token refresh must return the user to Login")
        XCTAssertFalse(app.staticTexts["4,5 / 5"].exists, "An unauthorized Grades response must not fall back to the encrypted snapshot")
        XCTAssertFalse(app.buttons["portalContextMenu"].exists)
        attachLiveScreenshot(app, name: "LS-SP02-07-ios-grades-401-cache-blocked")
    }

    @MainActor
    func testDiagnosticAttendanceLoadingAccessibilityDuringFilteredRequest() throws {
        let app = try launchLiveAttendanceStudent()
        defer {
            _ = logoutLiveSessionIfPresent(app)
            app.terminate()
        }

        let attendanceLink = app.buttons["studentDashboardOpenAttendance"]
        XCTAssertTrue(attendanceLink.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile School"].exists)
        attendanceLink.tap()
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)
        XCTAssertTrue(app.staticTexts["Synthetic attendance note."].exists)
        let dateLabels = app.staticTexts.matching(identifier: "studentAttendanceDate").allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(
            dateLabels.contains { $0.localizedCaseInsensitiveContains("2 dic") || $0.localizedCaseInsensitiveContains("Dec 2") },
            "Attendance must display the fixture's civil date December 2, 2026"
        )

        let periodPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Attendance Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()

        Thread.sleep(forTimeInterval: 0.5)
        let allowedIdentifiers: Set<String> = [
            "studentAttendance", "studentAttendancePeriodFilter", "studentAttendanceLoadingIndicator",
            "studentAttendanceDate", "studentAttendanceRetry",
        ]
        let allowedLabels: Set<String> = [
            "Actualizando asistencia…", "Updating attendance…", "Cargando asistencia…", "Loading attendance…",
            "Synthetic Attendance Period 1", "Synthetic Attendance Mathematics", "Ausente", "Absent",
        ]
        let allowedRoles: Set<String> = [
            "StaticText", "Other", "Picker", "Button", "ScrollView", "ProgressIndicator", "ActivityIndicator",
        ]
        let allElements = app.descendants(matching: .any)
        var accessibleAttendanceNodes: [[String: String]] = []
        for identifier in allowedIdentifiers {
            let element = allElements.matching(identifier: identifier).firstMatch
            guard element.exists else { continue }
            let role = String(describing: element.elementType)
            guard allowedRoles.contains(role) else { continue }
            accessibleAttendanceNodes.append([
                "role": role,
                "label": allowedLabels.contains(element.label) ? element.label : "",
                "identifier": identifier,
            ])
        }
        for label in allowedLabels {
            let element = allElements.matching(NSPredicate(format: "label == %@", label)).firstMatch
            guard element.exists else { continue }
            let role = String(describing: element.elementType)
            guard allowedRoles.contains(role) else { continue }
            accessibleAttendanceNodes.append([
                "role": role,
                "label": label,
                "identifier": allowedIdentifiers.contains(element.identifier) ? element.identifier : "",
            ])
        }
        let snapshot = try JSONSerialization.data(withJSONObject: accessibleAttendanceNodes, options: [.sortedKeys])
        print("ATTENDANCE_A11Y_DIAGNOSTIC=" + String(decoding: snapshot, as: UTF8.self))

        Thread.sleep(forTimeInterval: 6.5)
        XCTAssertTrue(periodPicker.label.contains("Synthetic Attendance Period 1"))
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].exists)
        XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)
        XCTAssertTrue(app.staticTexts["Synthetic attendance note."].exists)
    }

    @MainActor
    func testLiveStudentAttendancePeriodSelectionFiltersAndCapturesEvidence() throws {
        let app = try launchLiveAttendanceStudent()
        defer {
            _ = logoutLiveSessionIfPresent(app)
            app.terminate()
        }

        let attendanceLink = app.buttons["studentDashboardOpenAttendance"]
        XCTAssertTrue(attendanceLink.waitForExistence(timeout: 20))
        attendanceLink.tap()

        let attendanceScreen = app.descendants(matching: .any)["studentAttendance"]
        XCTAssertTrue(attendanceScreen.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)
        XCTAssertTrue(app.staticTexts["Synthetic attendance note."].exists)
        let attendanceDates = app.staticTexts.matching(identifier: "studentAttendanceDate")
        XCTAssertTrue(attendanceDates.firstMatch.waitForExistence(timeout: 5))
        let renderedDateLabels = attendanceDates.allElementsBoundByIndex.map(\.label)
        let civilDateLabels = renderedDateLabels.filter { $0.contains("2026") }
        XCTAssertFalse(civilDateLabels.isEmpty, "The attendance civil date must be exposed to UI automation")
        XCTAssertTrue(civilDateLabels.allSatisfy { $0.contains("2") && !$0.contains(":") }, "Attendance is a civil date and must show December 2 without an artificial time")
        XCTAssertTrue(civilDateLabels.allSatisfy { !$0.localizedCaseInsensitiveContains("dec 1") && !$0.localizedCaseInsensitiveContains("1 dic") })

        let periodPicker = app.descendants(matching: .any)["studentAttendancePeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Attendance Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()

        XCTAssertTrue(
            periodPicker.waitForExistence(timeout: 5),
            "The selected attendance period must remain visible while the filtered request is in flight"
        )
        XCTAssertTrue(
            periodPicker.label.contains("Synthetic Attendance Period 1"),
            "The Picker button label must expose the selected attendance period"
        )
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-attendance-loading-period-selected")
        let retry = app.buttons.matching(
            NSPredicate(
                format: "identifier == %@ OR label == %@ OR label == %@",
                "studentAttendanceRetry",
                "Reintentar",
                "Retry"
            )
        ).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 20), "The filtered request must encounter the controlled HTTP 503.")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-attendance-http-503")
        retry.tap()
        XCTAssertTrue(
            periodPicker.waitForExistence(timeout: 5),
            "Retry must restore the selected filter while the original query is repeated"
        )
        XCTAssertTrue(
            periodPicker.label.contains("Synthetic Attendance Period 1"),
            "The selected period label must remain visible after Retry"
        )
        XCTAssertTrue(app.staticTexts["Synthetic Attendance Mathematics"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic attendance note."].exists)
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-attendance-period-filtered")
    }

    @MainActor
    func testLiveStudentGradesRetryAfterServiceUnavailable() throws {
        let app = try launchLiveGradesStudent()
        defer { _ = logoutLiveSessionIfPresent(app) }

        openGrades(in: app)
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        let periodPicker = app.descendants(matching: .any)["studentGradesPeriodFilter"]
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        periodPicker.tap()
        let periodOption = app.buttons["Synthetic Period 1"]
        XCTAssertTrue(periodOption.waitForExistence(timeout: 5))
        periodOption.tap()

        XCTAssertTrue(app.staticTexts["Cargando calificaciones…"].waitForExistence(timeout: 5), "The selected period request must remain in loading while the synthetic proxy prepares its HTTP 503 response")
        attachLiveScreenshot(app, name: "LS-SP02-07-ios-grades-loading-period-selected")
        let retry = app.buttons["Reintentar"]
        XCTAssertTrue(retry.waitForExistence(timeout: 20), "The real HTTP 503 must show a recoverable grades error.")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-grades-http-503")
        retry.tap()
        XCTAssertTrue(app.staticTexts["Cargando calificaciones…"].waitForExistence(timeout: 5), "Retry must issue the selected-period request and expose the loading state")
        attachLiveScreenshot(app, name: "LS-SP02-07-ios-grades-retry-loading-period-selected")
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Quiz 1"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["4,5 / 5"].exists)
        XCTAssertTrue(app.staticTexts["Synthetic pedagogical feedback for the mobile student."].exists)
        XCTAssertTrue(periodPicker.waitForExistence(timeout: 5))
        XCTAssertTrue(periodPicker.label.contains("Synthetic Period 1"), "The selected period must remain visible after the retry response")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-grades-recovered-after-retry")
    }

    @MainActor
    private func launchLiveGradesStudent() throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The isolated loopback backend and synthetic student credentials are required")
        }

        let app = XCUIApplication()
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
        app.buttons["loginSubmitButton"].tap()

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let institution = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")).firstMatch
            XCTAssertTrue(institution.waitForExistence(timeout: 5))
            institution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let student = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(student.waitForExistence(timeout: 5))
            student.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["portalContextMenu"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    private func launchLiveAttendanceStudent(
        offlineGrantSuiteName: String? = nil,
        staleDashboardSnapshot: Bool = false,
        additionalLaunchArguments: [String] = []
    ) throws -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The run-owned loopback Backend and synthetic student credentials are required")
        }

        let app = XCUIApplication()
        app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        if let offlineGrantSuiteName {
            app.launchArguments = ["--ui-test-offline-signed-grant"] + additionalLaunchArguments
            if staleDashboardSnapshot {
                app.launchArguments.append(contentsOf: [
                    "--ui-test-stale-dashboard-clock",
                    "--lumino-test-refresh-handler-marker",
                ])
            }
            app.launchEnvironment["LUMINO_UI_TEST_CONTEXT_SUITE"] = offlineGrantSuiteName
            UserDefaults(suiteName: offlineGrantSuiteName)?.removePersistentDomain(forName: offlineGrantSuiteName)
        }
        app.launch()

        let emailField = app.textFields["loginEmailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["loginPasswordField"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["loginSubmitButton"].tap()

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let institution = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")).firstMatch
            XCTAssertTrue(institution.waitForExistence(timeout: 5))
            institution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let student = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(student.waitForExistence(timeout: 5))
            student.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["portalContextMenu"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Student"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    private func openAttendance(in app: XCUIApplication) {
        let link = app.buttons["studentDashboardOpenAttendance"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentAttendance"].waitForExistence(timeout: 20))
    }

    @MainActor
    private func openGrades(in app: XCUIApplication) {
        let gradesLink = app.descendants(matching: .any)["studentDashboardOpenGrades"]
        XCTAssertTrue(gradesLink.waitForExistence(timeout: 10))
        gradesLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentGrades"].waitForExistence(timeout: 20))
    }

    @MainActor
    func testLiveStudentScheduleScreenUsesRealMobileSessionAndCapturesEvidence() throws {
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
        let dashboardStudentName = app.staticTexts["studentDashboardStudentName"]
        XCTAssertTrue(dashboardStudentName.waitForExistence(timeout: 30))
        XCTAssertEqual(dashboardStudentName.label, "Synthetic Mobile Student")

        let scheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10))
        scheduleTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSchedule"].waitForExistence(timeout: 20))

        let previousScheduleDay = app.buttons["studentSchedulePreviousDay"]
        XCTAssertTrue(previousScheduleDay.waitForExistence(timeout: 5))
        let expectedSubject = app.staticTexts["Synthetic Mobile Mathematics"]
        let expectedRoom = app.staticTexts["Synthetic Mobile Room 9A"]
        for _ in 0..<7 where !expectedRoom.exists {
            previousScheduleDay.tap()
        }
        XCTAssertTrue(expectedSubject.waitForExistence(timeout: 10), "The live schedule must contain the synthetic assigned subject")
        XCTAssertTrue(expectedRoom.waitForExistence(timeout: 10), "The live schedule must contain the assigned synthetic room")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-schedule")
    }

    @MainActor
    func testLiveSubjectsAndScheduleAreAvailableDuringAuthorizedOfflineSession() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              let parsedURL = URL(string: baseURL) else {
            throw XCTSkip("The isolated synthetic Backend and credentials are required")
        }

        let physicalBridgeEnabled = environment["LUMINO_UI_TEST_TLS_HOST"] != nil
        guard (physicalBridgeEnabled && parsedURL.scheme == "https") || (!physicalBridgeEnabled && parsedURL.host == "127.0.0.1") else {
            throw XCTSkip("The run-owned HTTPS private Wi-Fi bridge or isolated loopback Backend is required")
        }

        let app = XCUIApplication()
        let pathObserver = physicalBridgeEnabled ? PhysicalNetworkPathObserver() : nil
        let contextSuiteName = "com.wokant.LuminoStudy.uitest.offline-context.\(UUID().uuidString.lowercased())"
        func attachSanitizedTabSelectionState(expected: String) {
            let tabTitles = ["Inicio", "Horario", "Asignaturas", "Más"]
            let tabStates = tabTitles.map { title in
                let tab = app.tabBars.buttons[title]
                return "\(title){exists=\(tab.exists),hittable=\(tab.isHittable),selected=\(tab.isSelected)}"
            }.joined(separator: ";")
            let selectedTabs = tabTitles.filter { app.tabBars.buttons[$0].exists && app.tabBars.buttons[$0].isSelected }
            let attachment = XCTAttachment(string: "expected=\(expected); selectedTabs=[\(selectedTabs.joined(separator: ","))]; tabs=[\(tabStates)]")
            attachment.name = "LS-SP02-05 sanitized tab selection state"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        UserDefaults(suiteName: contextSuiteName)?.removePersistentDomain(forName: contextSuiteName)
        func configureLaunch() {
            app.launchArguments = physicalBridgeEnabled
                ? ["--ui-test-offline-signed-grant", "--lumino-ui-test-tls-bridge"]
                : ["--ui-test-offline-signed-grant"]
            app.launchArguments.append("--ui-test-offline-persistence-diagnostics")
            app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
            app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
            app.launchEnvironment["LUMINO_UI_TEST_CONTEXT_SUITE"] = contextSuiteName
            for key in ["LUMINO_UI_TEST_RUN_ID", "LUMINO_UI_TEST_OFFLINE_DIAGNOSTIC_URL"] {
                if let value = environment[key] { app.launchEnvironment[key] = value }
            }
            for key in ["LUMINO_UI_TEST_TLS_HOST", "LUMINO_UI_TEST_TLS_PORT", "LUMINO_UI_TEST_TLS_CA_PEM_BASE64", "LUMINO_UI_TEST_BRIDGE_TOKEN"] {
                if let value = environment[key] { app.launchEnvironment[key] = value }
            }
        }
        var hasAuthenticated = false
        defer {
            if hasAuthenticated && app.state == .runningForeground { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
            UserDefaults(suiteName: contextSuiteName)?.removePersistentDomain(forName: contextSuiteName)
        }

        if let pathObserver {
            let initialPathSatisfied = await pathObserver.waitFor(.satisfied, timeout: 15)
            XCTAssertTrue(initialPathSatisfied, "The physical device must start with a usable network path")
        }
        configureLaunch()
        app.launch()

        let emailField = app.textFields["loginEmailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["loginPasswordField"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["loginSubmitButton"].tap()

        if physicalBridgeEnabled {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let localNetworkAlert = springboard.alerts.matching(
                NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "local network", "red local")
            ).firstMatch
            if localNetworkAlert.waitForExistence(timeout: 8) {
                print("LS-SP02-05 OWNER ACTION: allow Lumino Study to access the local network in the iOS prompt.")
                let alertDismissed = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "exists == false"),
                    object: localNetworkAlert
                )
                let result = await XCTWaiter.fulfillment(of: [alertDismissed], timeout: 120)
                XCTAssertEqual(result, .completed, "The local-network permission prompt must be resolved by the device owner")
            }
        }

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let institution = app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")
            ).firstMatch
            XCTAssertTrue(institution.waitForExistence(timeout: 5))
            institution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let student = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(student.waitForExistence(timeout: 5))
            student.tap()
        }
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30))
        hasAuthenticated = true

        if let pathObserver, let moduleName = environment["LUMINO_UI_TEST_PHYSICAL_MODULE"] {
            let module = try XCTUnwrap(PhysicalRecoveryModule(rawValue: moduleName))
            try await verifyPhysicalRecovery(module, in: app, pathObserver: pathObserver)
            if module == .grades || module == .attendance { app.navigationBars.buttons.firstMatch.tap() }
            XCTAssertTrue(logoutLiveSessionIfPresent(app), "The synthetic session must be invalidated after the physical validation")
            hasAuthenticated = false
            return
        }

        let dashboardStatus = app.descendants(matching: .any)["dashboardOfflineSnapshotStatus"]
        XCTAssertTrue(app.staticTexts["studentDashboardStudentName"].waitForExistence(timeout: 20), "The live Dashboard must load before the connectivity transition")
        XCTAssertTrue(dashboardStatus.waitForExistence(timeout: 10), "The online Dashboard response must persist its authorized snapshot")
        XCTAssertTrue(
            ["Guardado para consulta sin conexión", "Saved for offline use"].contains(dashboardStatus.label),
            "Dashboard must begin in its online status"
        )
        attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-online-stored")

        let scheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10))
        scheduleTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSchedule"].waitForExistence(timeout: 20))
        let previousScheduleDay = app.buttons["studentSchedulePreviousDay"]
        XCTAssertTrue(previousScheduleDay.waitForExistence(timeout: 5))
        let expectedScheduleSubject = app.staticTexts["Synthetic Mobile Mathematics"]
        let expectedScheduleRoom = app.staticTexts["Synthetic Mobile Room 9A"]
        for _ in 0..<7 where !expectedScheduleRoom.exists {
            previousScheduleDay.tap()
        }
        XCTAssertTrue(expectedScheduleSubject.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Room 9A"].waitForExistence(timeout: 10))
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-schedule-online")

        let subjectsTab = app.tabBars.buttons["Asignaturas"]
        XCTAssertTrue(subjectsTab.waitForExistence(timeout: 5))
        subjectsTab.tap()
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-subjects-online")

        if pathObserver != nil {
            let homeTab = app.tabBars.buttons["Inicio"]
            XCTAssertTrue(homeTab.waitForExistence(timeout: 5))
            homeTab.tap()
            XCTAssertTrue(app.staticTexts["studentDashboardStudentName"].exists)
            XCTAssertTrue(
                ["Guardado para consulta sin conexión", "Saved for offline use"].contains(dashboardStatus.label),
                "Dashboard must remain online and active before the path transition"
            )
        }

        var physicalPathBecameUnavailable = true
        if let pathObserver {
            print("LS-SP02-05 OWNER ACTION: enable Airplane Mode and confirm Wi-Fi is off; keep it enabled until offline Dashboard, Subjects and Schedule are visible.")
            physicalPathBecameUnavailable = await pathObserver.waitFor(.unsatisfied, timeout: 300)
            if physicalPathBecameUnavailable {
                attachConnectivityTransition("physical_path=unsatisfied; observer=Network.NWPathMonitor")
            } else {
                let statusHistory = pathObserver.sanitizedStatusHistory().joined(separator: ",")
                let attachment = XCTAttachment(string: "expected=unsatisfied; observed=[\(statusHistory)]")
                attachment.name = "LS-SP02-05 NWPathMonitor timeout status history"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        } else {
            try await setSyntheticProxyAvailability(baseURL: baseURL, available: false)
        }
        XCTAssertTrue(physicalPathBecameUnavailable, "The app process must remain active until the network transition is observed")
        XCTAssertTrue(app.buttons["portalContextMenu"].exists, "An already authorized process must keep the active portal during offline access")
        if pathObserver == nil {
            // The proxy changes transport availability without a system path callback.
            let subjects = app.descendants(matching: .any)["studentSubjects"]
            XCTAssertTrue(subjects.waitForExistence(timeout: 5))
            let start = subjects.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            let end = subjects.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            start.press(forDuration: 0.1, thenDragTo: end)
        }

        var offlineDashboardStatus: XCUIElement?
        if pathObserver != nil {
            let offlineDashboardState = XCTNSPredicateExpectation(
                predicate: NSPredicate(
                    format: "label CONTAINS %@ OR label CONTAINS %@",
                    "Información almacenada",
                    "Stored information"
                ),
                object: dashboardStatus
            )
            let offlineDashboardResult = await XCTWaiter.fulfillment(of: [offlineDashboardState], timeout: 15)
            XCTAssertEqual(offlineDashboardResult, .completed, "The real connectivity-loss callback must reload the partial Dashboard snapshot")
            XCTAssertTrue(
                dashboardStatus.label.contains("Información almacenada") || dashboardStatus.label.contains("Stored information")
            )
            XCTAssertFalse(app.staticTexts["studentDashboardStudentName"].exists, "The offline Dashboard must not expose profile data omitted from its snapshot")
            XCTAssertFalse(app.staticTexts["studentDashboardInstitution"].exists, "The offline Dashboard must not expose institution profile data")
            XCTAssertTrue(
                app.otherElements["studentDashboardOfflineUnavailable"].exists
                    || app.staticTexts["Información no disponible sin conexión"].exists,
                "Dashboard must show the existing partial-availability state offline"
            )
            XCTAssertFalse(app.staticTexts["Private task title"].exists)
            XCTAssertFalse(app.staticTexts["Private event title"].exists)
            offlineDashboardStatus = dashboardStatus
            attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-offline-active-session")
            let subjectsTab = app.tabBars.buttons["Asignaturas"]
            guard subjectsTab.exists, subjectsTab.isHittable, !subjectsTab.isSelected else {
                attachSanitizedTabSelectionState(expected: "Asignaturas exists+hittable+not-selected")
                XCTFail("The Subjects tab must be available and unselected before tapping from offline Dashboard")
                print("LS-SP02-05 OWNER ACTION: test aborted at tab selection; restore Wi-Fi and disable Airplane Mode on the iPhone.")
                return
            }
            subjectsTab.tap()
            let subjectsTabSelected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isSelected == true"),
                object: subjectsTab
            )
            let subjectsSelectionResult = await XCTWaiter.fulfillment(of: [subjectsTabSelected], timeout: 5)
            guard subjectsSelectionResult == .completed else {
                attachSanitizedTabSelectionState(expected: "Asignaturas selected after tap")
                XCTFail("The Subjects tab tap must select Asignaturas before offline snapshot assertions")
                print("LS-SP02-05 OWNER ACTION: test aborted at tab selection; restore Wi-Fi and disable Airplane Mode on the iPhone.")
                return
            }
        }

        let offlineBannerVisible = app.staticTexts["Consulta sin conexión"].waitForExistence(timeout: 10)
        let offlineTimestampVisible = app.staticTexts["Última actualización"].exists
        let offlineFreshnessVisible = app.staticTexts["Información actualizada"].exists
            || app.staticTexts["Información desactualizada"].exists
        let offlineSubjectVisible = app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 10)
        attachOfflineSubjectsVisualAssertions(
            visualAssertions: [
                "offlineBannerVisible": offlineBannerVisible,
                "offlineTimestampVisible": offlineTimestampVisible,
                "offlineFreshnessVisible": offlineFreshnessVisible,
                "offlineSubjectVisible": offlineSubjectVisible,
            ]
        )
        let offlineSubjectsAvailable = offlineBannerVisible
            && offlineTimestampVisible
            && offlineFreshnessVisible
            && offlineSubjectVisible
        XCTAssertTrue(offlineSubjectsAvailable, "The active process must read the authorized encrypted Subjects snapshot")
        if offlineSubjectsAvailable { attachLiveScreenshot(app, name: "LS-SP02-05-ios-subjects-offline-active-session") }

        let offlineScheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(offlineScheduleTab.waitForExistence(timeout: 5))
        offlineScheduleTab.tap()
        let offlineScheduleBannerVisible = app.staticTexts["Consulta sin conexión"].waitForExistence(timeout: 10)
        let timestampVisible = app.staticTexts["Última actualización"].exists
            && (app.staticTexts["Información actualizada"].exists || app.staticTexts["Información desactualizada"].exists)
        let previousDay = app.buttons["studentSchedulePreviousDay"]
        let previousDayAvailable = previousDay.waitForExistence(timeout: 5)
        let monday = app.staticTexts.matching(
            NSPredicate(format: "label ==[c] %@ OR label ==[c] %@", "Monday", "lunes")
        ).firstMatch
        if previousDayAvailable {
            for _ in 0..<7 where !monday.exists { previousDay.tap() }
        }
        let cachedSubjectVisible = app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 10)
        let civilTimeVisible = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "8:00")).firstMatch.exists
        let minimizedRoomField = !app.staticTexts["Synthetic Mobile Room 9A"].exists
        let offlineScheduleAvailable = offlineScheduleBannerVisible && timestampVisible && cachedSubjectVisible
            && previousDayAvailable && monday.exists && civilTimeVisible && minimizedRoomField
        XCTAssertTrue(offlineScheduleAvailable, "The active process must read the authorized minimized Schedule snapshot")
        if offlineScheduleAvailable { attachLiveScreenshot(app, name: "LS-SP02-05-ios-schedule-offline-active-session") }

        if pathObserver != nil {
            let homeTab = app.tabBars.buttons["Inicio"]
            if !homeTab.exists || !homeTab.isHittable || homeTab.isSelected {
                attachSanitizedTabSelectionState(expected: "Inicio exists+hittable+not-selected")
                XCTFail("The Home tab must be available and unselected before returning from Schedule")
                print("LS-SP02-05 OWNER ACTION: test tab selection failed; restore Wi-Fi and disable Airplane Mode on the iPhone.")
            } else {
                homeTab.tap()
                let homeTabSelected = XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "isSelected == true"),
                    object: homeTab
                )
                let homeSelectionResult = await XCTWaiter.fulfillment(of: [homeTabSelected], timeout: 5)
                if homeSelectionResult != .completed {
                    attachSanitizedTabSelectionState(expected: "Inicio selected after tap")
                    XCTFail("The Home tab tap must select Inicio before waiting for reconnection")
                    print("LS-SP02-05 OWNER ACTION: test tab selection failed; restore Wi-Fi and disable Airplane Mode on the iPhone.")
                } else {
                    XCTAssertTrue(
                        dashboardStatus.label.contains("Información almacenada") || dashboardStatus.label.contains("Stored information"),
                        "Dashboard must remain in its offline snapshot state before restoration"
                    )
                    attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-offline-active-session")
                }
            }
        }

        let offlineStatus = app.staticTexts["Consulta sin conexión"]
        if pathObserver == nil {
            subjectsTab.tap()
            XCTAssertTrue(offlineStatus.waitForExistence(timeout: 5))
        }
        if let pathObserver {
            print("LS-SP02-05 OWNER ACTION: disable Airplane Mode and restore Wi-Fi; wait for the online context to return.")
            let pathBecameAvailable = await pathObserver.waitFor(.satisfied, timeout: 300)
            var statusResult = XCTWaiter.Result.timedOut
            if physicalPathBecameUnavailable && app.state == .runningForeground {
                if let offlineDashboardStatus {
                    let onlineDashboardStatus = XCTNSPredicateExpectation(
                        predicate: NSPredicate(
                            format: "label == %@ OR label == %@",
                            "Guardado para consulta sin conexión",
                            "Saved for offline use"
                        ),
                        object: offlineDashboardStatus
                    )
                    statusResult = await XCTWaiter.fulfillment(of: [onlineDashboardStatus], timeout: 30)
                } else {
                    let statusRemoved = XCTNSPredicateExpectation(
                        predicate: NSPredicate(format: "exists == false"),
                        object: offlineStatus
                    )
                    statusResult = await XCTWaiter.fulfillment(of: [statusRemoved], timeout: 30)
                }
            }
            XCTAssertTrue(physicalPathBecameUnavailable, "NWPathMonitor must observe an actual offline transition")
            XCTAssertTrue(pathBecameAvailable, "NWPathMonitor must observe actual connectivity restoration")
            XCTAssertEqual(statusResult, .completed, "The active module must leave its offline state after the real path callback and successful Backend refresh")
            XCTAssertTrue(app.buttons["portalContextMenu"].exists, "Backend revalidation must preserve the authorized student context")
            XCTAssertTrue(offlineSubjectsAvailable, "The encrypted Subjects cache must render in the active authorized process")
            XCTAssertTrue(offlineScheduleAvailable, "The encrypted Schedule cache must render in the active authorized process")
            if offlineDashboardStatus != nil {
                let dashboardStudentName = app.staticTexts["studentDashboardStudentName"]
                XCTAssertTrue(dashboardStudentName.waitForExistence(timeout: 20), "A successful online refresh must restore the live Dashboard profile")
                XCTAssertTrue(
                    ["Guardado para consulta sin conexión", "Saved for offline use"].contains(offlineDashboardStatus?.label ?? ""),
                    "Dashboard must expose the exact online saved-for-offline status"
                )
                XCTAssertTrue(
                    revealDashboardStudentName(in: app),
                    "Dashboard must remain the visible active view throughout reconnection"
                )
                attachConnectivityTransition("dashboard=active; path=unsatisfied->satisfied; observer=Network.NWPathMonitor")
                attachLiveScreenshot(app, name: "LS-SP02-06-ios-dashboard-reconnected")
            } else {
                XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))
                attachConnectivityTransition("physical_path=unsatisfied->satisfied; observer=Network.NWPathMonitor")
                attachLiveScreenshot(app, name: "LS-SP02-05-ios-subjects-reconnected")
            }
        } else {
            try await setSyntheticProxyAvailability(baseURL: baseURL, available: true)
            let reconnectButton = app.buttons["Reanudar conexión de prueba"]
            XCTAssertTrue(reconnectButton.waitForExistence(timeout: 5))
            reconnectButton.tap()
            let statusRemoved = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: offlineStatus
            )
            await fulfillment(of: [statusRemoved], timeout: 20)
            XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["portalContextMenu"].exists, "Successful Backend revalidation must preserve the student portal context")
            attachLiveScreenshot(app, name: "LS-SP02-05-ios-subjects-reconnected")
        }

        XCTAssertTrue(logoutLiveSessionIfPresent(app), "The online session must be cleanly invalidated after the offline assertions")
        hasAuthenticated = false
    }

    private enum PhysicalRecoveryModule: String {
        case dashboard, subjects, schedule, grades, attendance
    }

    @MainActor
    private func verifyPhysicalRecovery(
        _ module: PhysicalRecoveryModule,
        in app: XCUIApplication,
        pathObserver: PhysicalNetworkPathObserver
    ) async throws {
        let offlineBanner = app.staticTexts["Consulta sin conexión"]
        let mathematics = app.staticTexts["Synthetic Mobile Mathematics"]
        let dashboardStatus = app.descendants(matching: .any)["dashboardOfflineSnapshotStatus"]
        let dashboardProfile = app.staticTexts["studentDashboardStudentName"]
        let scheduleRoom = app.staticTexts["Synthetic Mobile Room 9A"]
        let selectedPeriod: (picker: XCUIElement, label: String)?
        let offlineStatus: XCUIElement
        let onlineCanary: XCUIElement
        let offlineCanary: XCUIElement

        switch module {
        case .dashboard:
            offlineStatus = dashboardStatus
            onlineCanary = dashboardProfile
            offlineCanary = app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier == %@ OR label == %@ OR label == %@",
                "studentDashboardOfflineUnavailable", "Información no disponible sin conexión", "Information unavailable offline"
            )).firstMatch
            selectedPeriod = nil
        case .subjects:
            let tab = app.tabBars.buttons["Asignaturas"]
            XCTAssertTrue(tab.waitForExistence(timeout: 10))
            tab.tap()
            offlineStatus = offlineBanner
            onlineCanary = mathematics
            offlineCanary = mathematics
            selectedPeriod = nil
        case .schedule:
            let tab = app.tabBars.buttons["Horario"]
            XCTAssertTrue(tab.waitForExistence(timeout: 10))
            tab.tap()
            let previousDay = app.buttons["studentSchedulePreviousDay"]
            XCTAssertTrue(previousDay.waitForExistence(timeout: 10))
            for _ in 0..<7 where !scheduleRoom.exists { previousDay.tap() }
            offlineStatus = offlineBanner
            onlineCanary = scheduleRoom
            offlineCanary = mathematics
            selectedPeriod = nil
        case .grades:
            let more = app.tabBars.buttons["Más"]
            XCTAssertTrue(more.waitForExistence(timeout: 10))
            more.tap()
            let grades = app.buttons["portalDestination-Calificaciones"]
            XCTAssertTrue(grades.waitForExistence(timeout: 10))
            grades.tap()
            selectedPeriod = (app.descendants(matching: .any)["studentGradesPeriodFilter"], "Synthetic Period 1")
            offlineStatus = app.descendants(matching: .any)["studentGradesOfflineStatus"]
            onlineCanary = app.staticTexts["Synthetic Mobile Quiz 1"]
            offlineCanary = app.staticTexts["4,5 / 5"]
        case .attendance:
            openAttendance(in: app)
            selectedPeriod = (app.descendants(matching: .any)["studentAttendancePeriodFilter"], "Synthetic Attendance Period 1")
            offlineStatus = app.descendants(matching: .any)["studentAttendanceOfflineStatus"]
            onlineCanary = app.descendants(matching: .any).matching(NSPredicate(
                format: "label CONTAINS %@", "Synthetic attendance note."
            )).firstMatch
            offlineCanary = app.staticTexts["Synthetic Attendance Mathematics"]
        }

        if let selectedPeriod {
            selectPhysicalRecoveryPeriod(selectedPeriod.label, using: selectedPeriod.picker, in: app)
        }

        XCTAssertTrue(onlineCanary.waitForExistence(timeout: 20))
        let dashboardOnline = NSPredicate(format: "label == %@ OR label == %@", "Guardado para consulta sin conexión", "Saved for offline use")
        if module == .dashboard {
            let saved = XCTNSPredicateExpectation(predicate: dashboardOnline, object: dashboardStatus)
            let savedResult = await XCTWaiter.fulfillment(of: [saved], timeout: 15)
            XCTAssertEqual(savedResult, .completed)
        }
        let capture = "LS-SP02-ios-physical-\(module.rawValue)"
        attachLiveScreenshot(app, name: "\(capture)-online")

        print("LS-SP02 PHYSICAL OWNER OFFLINE: \(module.rawValue)")
        let lost = await pathObserver.waitFor(.unsatisfied, timeout: 300)
        XCTAssertTrue(lost, "NWPathMonitor must observe loss of connectivity")
        attachConnectivityTransition("module=\(module.rawValue); path=unsatisfied; observer=Network.NWPathMonitor")
        let offline = module == .dashboard
            ? NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "Información almacenada", "Stored information")
            : NSPredicate(format: "exists == true")
        let offlineExpectation = XCTNSPredicateExpectation(predicate: offline, object: offlineStatus)
        let offlineResult = await XCTWaiter.fulfillment(of: [offlineExpectation], timeout: 20)
        XCTAssertEqual(offlineResult, .completed, "The view must enter its own offline state before restoration")
        XCTAssertTrue(offlineCanary.waitForExistence(timeout: 10), "The authorized cached row must remain visible")
        if module != .subjects {
            XCTAssertFalse(onlineCanary.exists, "The offline snapshot must omit online-only data")
        }
        if module == .grades {
            XCTAssertTrue(app.staticTexts["Evaluación"].exists)
            XCTAssertFalse(app.staticTexts["Synthetic pedagogical feedback for the mobile student."].exists)
        } else if module == .attendance {
            XCTAssertTrue(app.staticTexts["Ausente"].exists || app.staticTexts["Absent"].exists)
        }
        attachLiveScreenshot(app, name: "\(capture)-offline")

        print("LS-SP02 PHYSICAL OWNER RESTORE: \(module.rawValue)")
        let restored = await pathObserver.waitFor(.satisfied, timeout: 300)
        XCTAssertTrue(restored, "NWPathMonitor must observe restored connectivity")
        let online = module == .dashboard ? dashboardOnline : NSPredicate(format: "exists == false")
        let onlineExpectation = XCTNSPredicateExpectation(predicate: online, object: offlineStatus)
        let onlineResult = await XCTWaiter.fulfillment(of: [onlineExpectation], timeout: 30)
        XCTAssertEqual(onlineResult, .completed, "The same view must leave its offline state automatically")
        XCTAssertTrue(onlineCanary.waitForExistence(timeout: 10), "The same view must restore its module-specific online state")
        if let selectedPeriod { XCTAssertTrue(selectedPeriod.picker.label.contains(selectedPeriod.label)) }
        if module == .dashboard { XCTAssertTrue(revealDashboardStudentName(in: app)) }
        attachConnectivityTransition("module=\(module.rawValue); path=satisfied->unsatisfied->satisfied; observer=Network.NWPathMonitor")
        attachLiveScreenshot(app, name: "\(capture)-reconnected")
        print("LS-SP02 PHYSICAL UI RECOVERED: \(module.rawValue)")
    }

    @MainActor
    private func selectPhysicalRecoveryPeriod(_ period: String, using picker: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.tap()
        let option = app.buttons[period]
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        option.tap()
        XCTAssertTrue(picker.label.contains(period), "The signed snapshot must use the selected fixture period")
    }

    @MainActor
    func testSubjectsScheduleRefreshAfterRealSimulatorWiFiRecovery() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            throw XCTSkip("The isolated loopback Backend and synthetic student credentials are required")
        }

        let app = XCUIApplication()
        let contextSuiteName = "com.wokant.LuminoStudy.uitest.nwpath-context.\(UUID().uuidString)"
        UserDefaults(suiteName: contextSuiteName)?.removePersistentDomain(forName: contextSuiteName)
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        let normalizedWiFiLabel: (String) -> String = { value in
            value.lowercased()
                .replacingOccurrences(of: "‑", with: "-")
                .replacingOccurrences(of: "–", with: "-")
                .replacingOccurrences(of: "−", with: "-")
        }
        let wifiLabeledElements: (XCUIApplication) -> [XCUIElement] = { application in
            application.descendants(matching: .any).allElementsBoundByIndex.filter { element in
                let label = normalizedWiFiLabel("\(element.identifier) \(element.label)")
                return label.contains("wi-fi") || label.contains("wifi") || label.contains("wlan")
            }
        }
        let wifiRows: (XCUIApplication) -> [XCUIElement] = { application in
            wifiLabeledElements(application).filter {
                $0.elementType == .cell || $0.elementType == .button || $0.elementType == .other
            }
        }
        let wifiControls: (XCUIApplication) -> [XCUIElement] = { application in
            wifiLabeledElements(application).filter {
                $0.elementType == .switch || $0.elementType == .button
            }
        }

        // Verify the simulator can start from a connected baseline before login
        // generates any Backend traffic. Never change Wi-Fi during preflight.
        settings.launch()
        let baselineWiFiRows = wifiRows(settings)
        guard baselineWiFiRows.count == 1, baselineWiFiRows[0].waitForExistence(timeout: 10) else {
            settings.terminate()
            throw XCTSkip("A unique Simulator Wi-Fi settings row could not be identified before Backend requests")
        }
        baselineWiFiRows[0].tap()
        let baselineWiFiControls = wifiControls(settings)
        guard baselineWiFiControls.count == 1,
              baselineWiFiControls[0].waitForExistence(timeout: 10),
              baselineWiFiControls[0].elementType == .switch,
              (baselineWiFiControls[0].value as? String) == "1" else {
            settings.terminate()
            throw XCTSkip("A unique Wi-Fi switch must be verifiably ON before Backend requests; no network state was changed")
        }
        attachConnectivityTransition("simulator_wifi_baseline=ON; unique_control=verified; before_login")
        settings.terminate()

        var hasAuthenticated = false
        var wifiWasChanged = false
        defer {
            if wifiWasChanged {
                if settings.state != .runningForeground { settings.launch() }
                let restoreControls = wifiControls(settings)
                if restoreControls.count == 1,
                   restoreControls[0].elementType == .switch,
                   restoreControls[0].waitForExistence(timeout: 10),
                   (restoreControls[0].value as? String) == "0" {
                    restoreControls[0].tap()
                }
                XCTAssertEqual(restoreControls.count, 1, "A unique Wi-Fi switch must remain available for restoration")
                if restoreControls.count == 1 {
                    XCTAssertEqual(restoreControls[0].value as? String, "1", "Simulator Wi-Fi must be restored to its verified ON baseline")
                }
                attachConnectivityTransition("simulator_wifi=ON; restoration=verified")
                app.activate()
            }
            if app.state != .runningForeground {
                app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
                app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
                app.launchArguments = ["--ui-test-offline-signed-grant"]
                app.launch()
            }
            if hasAuthenticated { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
            UserDefaults(suiteName: contextSuiteName)?.removePersistentDomain(forName: contextSuiteName)
        }

        app.launchArguments = ["--ui-test-offline-signed-grant"]
        app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        app.launchEnvironment["LUMINO_UI_TEST_CONTEXT_SUITE"] = contextSuiteName
            for key in ["LUMINO_UI_TEST_RUN_ID", "LUMINO_UI_TEST_OFFLINE_DIAGNOSTIC_URL"] {
                if let value = environment[key] { app.launchEnvironment[key] = value }
            }
        app.launch()

        let emailField = app.textFields["loginEmailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 20))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["loginPasswordField"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5))
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["loginSubmitButton"].tap()

        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 5) {
            let institution = app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")
            ).firstMatch
            XCTAssertTrue(institution.waitForExistence(timeout: 5))
            institution.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let student = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(student.waitForExistence(timeout: 5))
            student.tap()
        }
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30))
        hasAuthenticated = true

        let scheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10))
        scheduleTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studentSchedule"].waitForExistence(timeout: 20))
        let previousDay = app.buttons["studentSchedulePreviousDay"]
        XCTAssertTrue(previousDay.waitForExistence(timeout: 5))
        let monday = app.staticTexts.matching(
            NSPredicate(format: "label ==[c] %@ OR label ==[c] %@", "Monday", "lunes")
        ).firstMatch
        let expectedScheduleSubject = app.staticTexts["Synthetic Mobile Mathematics"]
        for _ in 0..<7 where !expectedScheduleSubject.exists { previousDay.tap() }
        XCTAssertTrue(expectedScheduleSubject.waitForExistence(timeout: 10))
        XCTAssertTrue(monday.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "8:00")).firstMatch.exists)
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-nwpath-schedule-online")

        app.tabBars.buttons["Asignaturas"].tap()
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-nwpath-subjects-online")

        // Device-scoped guard: never alter a baseline that is off, unavailable, or ambiguous.
        settings.launch()
        let currentWiFiRows = wifiRows(settings)
        guard currentWiFiRows.count == 1, currentWiFiRows[0].waitForExistence(timeout: 10) else {
            XCTFail("Cannot uniquely identify the Simulator Wi-Fi settings row; no connectivity state was changed")
            return
        }
        currentWiFiRows[0].tap()
        let currentWiFiControls = wifiControls(settings)
        guard currentWiFiControls.count == 1,
              currentWiFiControls[0].elementType == .switch,
              currentWiFiControls[0].waitForExistence(timeout: 10),
              (currentWiFiControls[0].value as? String) == "1" else {
            XCTFail("Simulator Wi-Fi switch was unavailable, ambiguous, or not ON; no connectivity state was changed")
            return
        }
        attachConnectivityTransition("simulator_wifi_baseline=ON; unique_control=verified")
        currentWiFiControls[0].tap()
        wifiWasChanged = true
        XCTAssertEqual(currentWiFiControls[0].value as? String, "0", "The Simulator Wi-Fi switch must confirm OFF")
        attachConnectivityTransition("simulator_wifi=OFF; selector=Settings.Wi-Fi")
        settings.terminate()
        app.activate()
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 20), "The same process must retain its online-validated context during the network transition")
        XCTAssertTrue(app.tabBars.buttons["Asignaturas"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Consulta sin conexión"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 10))
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-nwpath-subjects-offline-active-session")

        let offlineScheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(offlineScheduleTab.waitForExistence(timeout: 5))
        offlineScheduleTab.tap()
        XCTAssertTrue(app.staticTexts["Consulta sin conexión"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Synthetic Mobile Room 9A"].exists, "Schedule snapshots must preserve the approved field minimization")
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-nwpath-schedule-offline-active-session")

        settings.launch()
        let offlineWiFiControls = wifiControls(settings)
        guard offlineWiFiControls.count == 1,
              offlineWiFiControls[0].elementType == .switch,
              offlineWiFiControls[0].waitForExistence(timeout: 10),
              (offlineWiFiControls[0].value as? String) == "0" else {
            XCTFail("A unique Wi-Fi switch must be verifiably OFF before restoring connectivity")
            return
        }
        offlineWiFiControls[0].tap()
        let wifiRestored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "1"),
            object: offlineWiFiControls[0]
        )
        await fulfillment(of: [wifiRestored], timeout: 10)
        XCTAssertEqual(offlineWiFiControls[0].value as? String, "1")
        attachConnectivityTransition("simulator_wifi=ON; transition=OFF_to_ON")
        settings.terminate()

        app.activate()
        let offlineStatus = app.staticTexts["Consulta sin conexión"]
        let statusRemoved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: offlineStatus
        )
        await fulfillment(of: [statusRemoved], timeout: 30)
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["portalContextMenu"].exists, "Backend revalidation after the real path transition must preserve the student context")
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-nwpath-schedule-reconnected")
        app.tabBars.buttons["Asignaturas"].tap()
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].waitForExistence(timeout: 20))
        attachLiveScreenshot(app, name: "LS-SP02-05-ios-nwpath-subjects-reconnected")
        XCTAssertTrue(logoutLiveSessionIfPresent(app), "The online session must be invalidated after the recovery assertions")
        hasAuthenticated = false
    }

    @MainActor
    private func attachConnectivityTransition(_ value: String) {
        let attachment = XCTAttachment(string: value)
        attachment.name = "LS-SP02-05 NWPath Simulator Wi-Fi transition"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testScheduleInterfaceMatrixAndLiveRetryToEmptyState() throws {
        let originalAppearance = XCUIDevice.shared.appearance
        defer { XCUIDevice.shared.appearance = originalAppearance }

        for language in ["es", "en"] {
            for appearance in ["light", "dark"] {
                let app = XCUIApplication()
                launch(app, scenario: "student", language: language, appearance: appearance, dashboardFixture: true)
                signInToFixture(app)

                let scheduleTab = app.tabBars.buttons[language == "en" ? "Schedule" : "Horario"]
                XCTAssertTrue(scheduleTab.waitForExistence(timeout: 5))
                scheduleTab.tap()
                let schedule = app.descendants(matching: .any)["studentSchedule"]
                XCTAssertTrue(schedule.waitForExistence(timeout: 5))

                let monday = language == "en" ? "Monday" : "lunes"
                let tuesday = language == "en" ? "Tuesday" : "martes"
                let previousDay = app.buttons["studentSchedulePreviousDay"]
                XCTAssertTrue(previousDay.waitForExistence(timeout: 5))
                for _ in 0..<7 where !app.staticTexts[monday].exists {
                    previousDay.tap()
                }
                XCTAssertTrue(app.staticTexts[monday].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].exists)
                app.buttons["studentScheduleNextDay"].tap()
                XCTAssertTrue(app.staticTexts[tuesday].waitForExistence(timeout: 5))
                let emptyDay = language == "en"
                    ? "No classes are scheduled for this day."
                    : "No hay clases programadas para este día."
                XCTAssertTrue(app.staticTexts[emptyDay].waitForExistence(timeout: 5))
                app.buttons["studentSchedulePreviousDay"].tap()
                XCTAssertTrue(app.staticTexts[monday].waitForExistence(timeout: 5))
                XCTAssertTrue(app.staticTexts["Synthetic Mobile Mathematics"].exists)

                attachLiveScreenshot(app, name: "LS-SP01-UI-ios-schedule-\(language)-\(appearance)")
                app.terminate()
            }
        }
        XCUIDevice.shared.appearance = originalAppearance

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
        app.launchArguments += ["-AppleLanguages", "(es)", "-AppleLocale", "es_CO"]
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
        XCTAssertTrue(app.staticTexts["Synthetic Mobile Student"].waitForExistence(timeout: 30))

        let scheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10))
        scheduleTab.tap()
        let loading = app.descendants(matching: .any)
            .matching(NSPredicate(
                format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@",
                "Cargando horario",
                "Loading schedule"
            ))
            .firstMatch
        XCTAssertTrue(loading.waitForExistence(timeout: 5), "The live request should expose its loading state before the controlled 503")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-schedule-loading")

        let errorMessage = app.staticTexts["No se pudo cargar el horario"]
        XCTAssertTrue(errorMessage.waitForExistence(timeout: 15), "A recoverable synthetic 503 should show the Schedule error state")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-schedule-http-503")
        let retryButton = app.buttons["Reintentar"]
        XCTAssertTrue(retryButton.exists)
        retryButton.tap()

        let emptySchedule = app.staticTexts["No hay horarios disponibles."]
        XCTAssertTrue(emptySchedule.waitForExistence(timeout: 20), "Retry should load the empty schedule returned by the synthetic Backend")
        XCTAssertTrue(app.buttons["portalContextMenu"].exists, "A schedule 503 must preserve the authenticated context")
        XCTAssertTrue(app.tabBars.buttons["Horario"].exists, "The authenticated student portal should remain on Schedule after retry")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-schedule-empty-after-retry")
    }

    @MainActor
    func testStudentMoreMenuOpensGradesModule() throws {
        let app = XCUIApplication()
        launch(app, scenario: "student", dashboardFixture: true)
        signInToFixture(app)

        let moreTab = app.tabBars.buttons["Más"]
        XCTAssertTrue(moreTab.waitForExistence(timeout: 10))
        moreTab.tap()

        let gradesDestination = app.buttons["portalDestination-Calificaciones"]
        XCTAssertTrue(gradesDestination.waitForExistence(timeout: 10))
        gradesDestination.tap()

        XCTAssertTrue(app.descendants(matching: .any)["studentGrades"].waitForExistence(timeout: 10))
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
    func testLiveDashboardRefreshAfterAccessTokenExpiry() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              let schoolID = environment["LUMINO_MOBILE_TEST_SCHOOL_ID"],
              let refreshObserverURL = environment["LUMINO_MOBILE_TEST_REFRESH_OBSERVER_URL"],
              let refreshHandlerURL = environment["LUMINO_MOBILE_TEST_REFRESH_HANDLER_URL"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            XCTFail("The isolated loopback backend, synthetic credentials, institution, and request observer are required")
            return
        }

        let app = XCUIApplication()
        var loginAttempted = false
        defer {
            if loginAttempted { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
        }
        app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        app.launchEnvironment["LUMINO_MOBILE_TEST_REFRESH_HANDLER_URL"] = refreshHandlerURL
        app.launchArguments.append("--lumino-test-refresh-handler-marker")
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
        let beforeLogin = try await mobileRefreshAudit(observerURL: refreshObserverURL)
        app.buttons["loginSubmitButton"].tap()
        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 10) {
            let school = app.buttons["institutionOption-\(schoolID)"]
            XCTAssertTrue(school.waitForExistence(timeout: 10))
            school.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let studentRole = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(studentRole.waitForExistence(timeout: 5))
            studentRole.tap()
        }

        let contextMenu = app.buttons["portalContextMenu"]
        let studentName = app.staticTexts["studentDashboardStudentName"]
        XCTAssertTrue(contextMenu.waitForExistence(timeout: 30))
        XCTAssertTrue(studentName.waitForExistence(timeout: 20))
        XCTAssertEqual(studentName.label, "Synthetic Mobile Student")

        let initialAudit = try await waitForDashboardRequest(observerURL: refreshObserverURL, after: beforeLogin, timeout: 15)
        XCTAssertTrue(initialAudit.events.contains { $0.path == "/api/v1/student-portal/dashboard" && $0.status == 200 },
                      "Successful live dashboard content must correspond to a real HTTP 200 through the observed proxy")
        // Wait until the current JWT has 7.5–14 seconds remaining: outside the
        // proactive-renewal window and within the configured HTTP request timeout.
        let beforeRefresh = try await waitForValidTokenNearExpiry(observerURL: refreshObserverURL, timeout: 90)
        let auditBeforeExpiry = beforeRefresh
        let refreshTrigger = app.buttons["debugDashboardRefreshTrigger"]
        XCTAssertTrue(refreshTrigger.waitForExistence(timeout: 10), "The DEBUG-only launch-argument hook must invoke the shared refresh handler")
        refreshTrigger.tap()
        XCTAssertTrue(studentName.waitForExistence(timeout: 30), "The dashboard must remain available after the original request refreshes and retries")
        XCTAssertTrue(contextMenu.exists, "A successful live refresh must preserve the authenticated portal shell")
        let afterMarkers = try await waitForRefreshMarkers(observerURL: refreshObserverURL, after: beforeRefresh, timeout: 10)
        let afterExpiry = try await waitForRefreshSequence(observerURL: refreshObserverURL, after: auditBeforeExpiry, timeout: 30)
        let relevantEvents = afterExpiry.events.dropFirst(auditBeforeExpiry.events.count)
        let orderedSummary = relevantEvents.map { "\($0.sequence) \($0.method) \($0.path) \($0.status)" }.joined(separator: " -> ")
        attachHTTPEventEvidence(relevantEvents, title: "LS-SP01-04-refresh-http-event-sequence")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard-refreshed-after-expiry")
        XCTAssertGreaterThan(afterMarkers.refreshHandlerCalls, beforeRefresh.refreshHandlerCalls,
                             "XCTest did not enter the shared refresh handler; HTTP events: \(orderedSummary)")
        XCTAssertGreaterThan(afterMarkers.refreshViewModelCalls, beforeRefresh.refreshViewModelCalls,
                             "The refresh handler did not call the dashboard ViewModel; HTTP events: \(orderedSummary)")
        XCTAssertGreaterThan(afterMarkers.refreshRepositoryCalls, beforeRefresh.refreshRepositoryCalls,
                             "The ViewModel did not reach the authenticated repository; HTTP events: \(orderedSummary)")
        let eventSignature = relevantEvents.map { "\($0.method) \($0.path) \($0.status)" }
        let revalidationBeforeRetry = [
            "GET /api/v1/student-portal/dashboard 401",
            "POST /api/v1/auth/refresh 200",
            "GET /api/v1/auth/me 200",
            "GET /api/v1/student-portal/dashboard 200",
        ]
        let revalidationAfterRetry = [
            "GET /api/v1/student-portal/dashboard 401",
            "POST /api/v1/auth/refresh 200",
            "GET /api/v1/student-portal/dashboard 200",
            "GET /api/v1/auth/me 200",
        ]
        XCTAssertTrue(
            eventSignature == revalidationBeforeRetry || eventSignature == revalidationAfterRetry,
            "Expected one expired dashboard request, one token refresh, one authorized-context revalidation, and one dashboard retry: \(orderedSummary)"
        )
        XCTAssertGreaterThan(afterExpiry.expiryDelayMs, 0, "The proxy must delay the request until the originally issued JWT expires")
        let dashboardScroll = app.scrollViews.containing(.staticText, identifier: "studentDashboardStudentName").firstMatch
        XCTAssertTrue(dashboardScroll.waitForExistence(timeout: 10))
        for _ in 0..<4 { dashboardScroll.swipeUp() }
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard-bottom")
        XCTAssertTrue(logoutLiveSessionIfPresent(app), "The diagnostic MOBILE session must be logged out after evidence capture")
        loginAttempted = false
    }

    @MainActor
    func testLiveDashboardPhysicalPullToRefresh() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              let schoolID = environment["LUMINO_MOBILE_TEST_SCHOOL_ID"],
              let refreshObserverURL = environment["LUMINO_MOBILE_TEST_REFRESH_OBSERVER_URL"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            XCTFail("The isolated loopback backend, synthetic credentials, institution, and request observer are required")
            return
        }

        let app = XCUIApplication()
        var loginAttempted = false
        defer {
            if loginAttempted { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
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

        let auditBeforeLogin = try await mobileRefreshAudit(observerURL: refreshObserverURL)
        app.buttons["loginSubmitButton"].tap()
        let institutionSelector = app.scrollViews["institutionSelectionScreen"]
        if institutionSelector.waitForExistence(timeout: 10) {
            let school = app.buttons["institutionOption-\(schoolID)"]
            XCTAssertTrue(school.waitForExistence(timeout: 10))
            school.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let studentRole = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(studentRole.waitForExistence(timeout: 5))
            studentRole.tap()
        }

        let studentName = app.staticTexts["studentDashboardStudentName"]
        XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 30))
        XCTAssertTrue(studentName.waitForExistence(timeout: 20))
        XCTAssertEqual(studentName.label, "Synthetic Mobile Student")
        let initialDashboard = try await waitForDashboardRequest(
            observerURL: refreshObserverURL,
            after: auditBeforeLogin,
            timeout: 15
        )
        XCTAssertTrue(initialDashboard.events.contains {
            $0.path == "/api/v1/student-portal/dashboard" && $0.method == "GET" && $0.status == 200
        }, "The initial dashboard content must come from the synthetic live backend")

        let dashboardScrollQuery = app.scrollViews.containing(.staticText, identifier: "studentDashboardStudentName")
        let dashboardScroll = dashboardScrollQuery.firstMatch
        XCTAssertTrue(dashboardScroll.waitForExistence(timeout: 10), "The dashboard must be exposed as a scroll view containing the student header")
        XCTAssertEqual(dashboardScrollQuery.count, 1, "The student header must resolve to one dashboard ScrollView")
        let scrollFrame = dashboardScroll.frame
        XCTAssertGreaterThan(scrollFrame.width, 0)
        XCTAssertGreaterThan(scrollFrame.height, 0)
        XCTAssertTrue(studentName.frame.minY >= scrollFrame.minY && studentName.frame.minY < scrollFrame.midY,
                      "The dashboard header must be at the top before the pull gesture")

        let auditBeforePull = try await mobileRefreshAudit(observerURL: refreshObserverURL)

        // Start on the visible dashboard header while the scroll view is at its
        // top edge, then drag downward through most of the viewport. Starting
        // from the header's center avoids the safe-area/navigation region at the
        // top of the ScrollView. This does not call the refresh handler.
        let gestureStart = studentName.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let gestureEnd = dashboardScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
        gestureStart.press(forDuration: 0.12, thenDragTo: gestureEnd)

        let lastSequenceBeforePull = auditBeforePull.events.last?.sequence ?? 0
        let refreshedAudit = try await waitForDashboardRequest(
            observerURL: refreshObserverURL,
            after: auditBeforePull,
            timeout: 20
        )
        let newDashboardEvents = refreshedAudit.events.filter {
            $0.sequence > lastSequenceBeforePull && $0.path == "/api/v1/student-portal/dashboard"
        }
        attachHTTPEventEvidence(newDashboardEvents, title: "LS-SP01-ios-dashboard-physical-pull-http-events")
        XCTAssertTrue(newDashboardEvents.contains { $0.method == "GET" && $0.status == 200 },
                      "The physical pull gesture must cause a successful live dashboard request")
        XCTAssertTrue(app.buttons["portalContextMenu"].exists, "The authenticated dashboard shell must remain available after refresh")
        XCTAssertEqual(studentName.label, "Synthetic Mobile Student", "The refreshed dashboard must remain populated")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard-physical-pull-refresh")
        XCTAssertTrue(logoutLiveSessionIfPresent(app), "The synthetic session must be logged out after gesture evidence capture")
        loginAttempted = false
    }

    @MainActor
    func testLiveLogoutAllRevokesRefreshAndClearsDashboard() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let baseURL = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              let email = environment["LUMINO_MOBILE_TEST_EMAIL"],
              let password = environment["LUMINO_MOBILE_TEST_PASSWORD"],
              let schoolID = environment["LUMINO_MOBILE_TEST_SCHOOL_ID"],
              let refreshObserverURL = environment["LUMINO_MOBILE_TEST_REFRESH_OBSERVER_URL"],
              URL(string: baseURL)?.host == "127.0.0.1" else {
            XCTFail("The isolated loopback backend, synthetic credentials, and request observer are required")
            return
        }

        let app = XCUIApplication()
        var loginAttempted = false
        defer {
            if loginAttempted { _ = logoutLiveSessionIfPresent(app) }
            app.terminate()
        }
        app.launchEnvironment["LUMINO_API_BASE_URL"] = baseURL
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        app.launch()
        let emailField = app.textFields["loginEmailField"]
        if !emailField.waitForExistence(timeout: 5) {
            XCTAssertTrue(
                logoutLiveSessionIfPresent(app),
                "Independent revocation setup must log out any prior synthetic app session before authenticating"
            )
        }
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
        if institutionSelector.waitForExistence(timeout: 10) {
            let school = app.buttons["institutionOption-\(schoolID)"]
            XCTAssertTrue(school.waitForExistence(timeout: 10))
            school.tap()
        }
        let roleSelector = app.scrollViews["roleSelectionScreen"]
        if roleSelector.waitForExistence(timeout: 5) {
            let studentRole = app.buttons["roleOption-STUDENT"]
            XCTAssertTrue(studentRole.waitForExistence(timeout: 5))
            studentRole.tap()
        }
        let contextMenu = app.buttons["portalContextMenu"]
        let studentName = app.staticTexts["studentDashboardStudentName"]
        XCTAssertTrue(contextMenu.waitForExistence(timeout: 30))
        XCTAssertTrue(studentName.waitForExistence(timeout: 20))

        let beforeRevokedRefresh = try await mobileRefreshAudit(observerURL: refreshObserverURL)
        try await revokeAllSyntheticSessions(baseURL: baseURL, email: email, password: password)
        attachHTTPEventEvidence(try await mobileRefreshAudit(observerURL: refreshObserverURL).events.dropFirst(beforeRevokedRefresh.events.count),
                                title: "LS-SP01-04-logout-all-request-events")
        // The access JWT is intentionally allowed to expire; logout-all revokes the
        // refresh family but does not retroactively invalidate a still-valid access JWT.
        try await Task.sleep(for: .seconds(65))
        let scheduleTab = app.tabBars.buttons["Horario"]
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 10), "The student schedule tab must be available to trigger a real academic request")
        scheduleTab.tap()
        let revokedRefresh = try await waitForRefreshAuditChange(
            observerURL: refreshObserverURL, after: beforeRevokedRefresh, expectedStatus: 401, timeout: 15
        )
        XCTAssertGreaterThan(revokedRefresh.statusCount(401), beforeRevokedRefresh.statusCount(401),
                             "The revoked MOBILE refresh request must receive HTTP 401")
        XCTAssertTrue(app.textFields["loginEmailField"].waitForExistence(timeout: 30), "A revoked MOBILE refresh session must expire back to login on the next portal request")
        XCTAssertFalse(contextMenu.exists)
        XCTAssertFalse(studentName.exists)
        XCTAssertFalse(app.staticTexts["Synthetic Mobile Mathematics"].exists, "Academic details must not remain accessible after session expiration")
        XCTAssertFalse(app.otherElements["studentDashboard"].exists, "The dashboard tree must be removed after session expiration")
        attachLiveScreenshot(app, name: "LS-SP01-UI-ios-dashboard-session-expired")
        loginAttempted = false
    }

    private func mobileRefreshAudit(observerURL: String) async throws -> MobileRefreshAudit {
        let url = try XCTUnwrap(URL(string: observerURL))
        XCTAssertEqual(url.host, "127.0.0.1", "The refresh observer must remain bound to loopback")
        let (data, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        return try JSONDecoder().decode(MobileRefreshAudit.self, from: data)
    }

    private func waitForRefreshMarkers(observerURL: String, after previous: MobileRefreshAudit, timeout: TimeInterval) async throws -> MobileRefreshAudit {
        let deadline = Date().addingTimeInterval(timeout)
        var current = try await mobileRefreshAudit(observerURL: observerURL)
        repeat {
            if current.refreshHandlerCalls > previous.refreshHandlerCalls
                && current.refreshViewModelCalls > previous.refreshViewModelCalls
                && current.refreshRepositoryCalls > previous.refreshRepositoryCalls { return current }
            try await Task.sleep(for: .milliseconds(250))
            current = try await mobileRefreshAudit(observerURL: observerURL)
        } while Date() < deadline
        return current
    }

    private func waitForDashboardRequest(observerURL: String, after previous: MobileRefreshAudit, timeout: TimeInterval) async throws -> MobileRefreshAudit {
        let deadline = Date().addingTimeInterval(timeout)
        var current = try await mobileRefreshAudit(observerURL: observerURL)
        repeat {
            if current.events.count > previous.events.count,
               current.events.dropFirst(previous.events.count).contains(where: { $0.path == "/api/v1/student-portal/dashboard" && $0.status != 0 }) {
                return current
            }
            try await Task.sleep(for: .milliseconds(250))
            current = try await mobileRefreshAudit(observerURL: observerURL)
        } while Date() < deadline
        return current
    }

    private func waitForRefreshSequence(observerURL: String, after previous: MobileRefreshAudit, timeout: TimeInterval) async throws -> MobileRefreshAudit {
        let deadline = Date().addingTimeInterval(timeout)
        var current = try await mobileRefreshAudit(observerURL: observerURL)
        repeat {
            let events = Array(current.events.dropFirst(previous.events.count))
            let signature = events.map { "\($0.method) \($0.path) \($0.status)" }
            let revalidationBeforeRetry = [
                "GET /api/v1/student-portal/dashboard 401",
                "POST /api/v1/auth/refresh 200",
                "GET /api/v1/auth/me 200",
                "GET /api/v1/student-portal/dashboard 200",
            ]
            let revalidationAfterRetry = [
                "GET /api/v1/student-portal/dashboard 401",
                "POST /api/v1/auth/refresh 200",
                "GET /api/v1/student-portal/dashboard 200",
                "GET /api/v1/auth/me 200",
            ]
            if signature == revalidationBeforeRetry || signature == revalidationAfterRetry {
                return current
            }
            try await Task.sleep(for: .milliseconds(250))
            current = try await mobileRefreshAudit(observerURL: observerURL)
        } while Date() < deadline
        return current
    }

    private func waitForValidTokenNearExpiry(observerURL: String, timeout: TimeInterval) async throws -> MobileRefreshAudit {
        let deadline = Date().addingTimeInterval(timeout)
        var current = try await mobileRefreshAudit(observerURL: observerURL)
        repeat {
            if (7_500...14_000).contains(current.millisecondsUntilAccessExpiry) {
                return current
            }
            try await Task.sleep(for: .milliseconds(250))
            current = try await mobileRefreshAudit(observerURL: observerURL)
        } while Date() < deadline
        XCTFail("No valid synthetic JWT entered the deterministic pre-expiry window")
        return current
    }

    private func attachHTTPEventEvidence<S: Sequence>(_ events: S, title: String) where S.Element == MobileHTTPEvent {
        let safeEvents = events.map { "\($0.sequence) \($0.method) \($0.path) HTTP \($0.status)" }.joined(separator: "\n")
        let attachment = XCTAttachment(string: safeEvents)
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attachOfflineSubjectsVisualAssertions(
        visualAssertions: [String: Bool]
    ) {
        let receipt: [String: Any] = [
            "schema": "lumino-offline-visual-assertions-v1",
            "visualAssertions": visualAssertions,
        ]
        let data = (try? JSONSerialization.data(withJSONObject: receipt, options: [.sortedKeys])) ?? Data("{}".utf8)
        let attachment = XCTAttachment(string: String(data: data, encoding: .utf8) ?? "{}")
        attachment.name = "LS-SP02-05-subjects-offline-visual-assertions"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForRefreshAuditChange(
        observerURL: String,
        after previous: MobileRefreshAudit,
        expectedStatus: Int,
        timeout: TimeInterval
    ) async throws -> MobileRefreshAudit {
        let deadline = Date().addingTimeInterval(timeout)
        var current = try await mobileRefreshAudit(observerURL: observerURL)
        repeat {
            if current.requests > previous.requests && current.statusCount(expectedStatus) > previous.statusCount(expectedStatus) {
                return current
            }
            try await Task.sleep(for: .milliseconds(250))
            current = try await mobileRefreshAudit(observerURL: observerURL)
        } while Date() < deadline
        return current
    }

    private struct MobileRefreshAudit: Decodable {
        let requests: Int
        let statusCounts: [String: Int]
        let refreshHandlerCalls: Int
        let refreshViewModelCalls: Int
        let refreshRepositoryCalls: Int
        let expiryDelayMs: Int
        let millisecondsUntilAccessExpiry: Int
        let events: [MobileHTTPEvent]

        func statusCount(_ status: Int) -> Int { statusCounts[String(status), default: 0] }
    }

    private struct MobileHTTPEvent: Decodable {
        let sequence: Int
        let method: String
        let path: String
        let status: Int
    }

    private func attachSanitizedAccessibilityHierarchy(
        _ app: XCUIApplication,
        syntheticEmail: String,
        syntheticPassword: String
    ) {
        var hierarchy = app.debugDescription
        for secret in [syntheticEmail, syntheticPassword] where !secret.isEmpty {
            hierarchy = hierarchy.replacingOccurrences(of: secret, with: "[SYNTHETIC VALUE REDACTED]")
        }
        hierarchy = hierarchy.replacingOccurrences(
            of: #"eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#,
            with: "[TOKEN REDACTED]",
            options: .regularExpression
        )
        let attachment = XCTAttachment(string: String(hierarchy.prefix(12_000)))
        attachment.name = "LS-SP01-04-sanitized-dashboard-accessibility-tree"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func revokeAllSyntheticSessions(baseURL: String, email: String, password: String) async throws {
        var loginRequest = URLRequest(url: try XCTUnwrap(URL(string: "\(baseURL)/auth/login")))
        loginRequest.httpMethod = "POST"
        loginRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        loginRequest.httpBody = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let (loginData, loginResponse) = try await URLSession.shared.data(for: loginRequest)
        XCTAssertEqual((loginResponse as? HTTPURLResponse)?.statusCode, 200, "Synthetic WEB login must succeed before revoking only the synthetic user's sessions")
        let loginPayload = try XCTUnwrap(JSONSerialization.jsonObject(with: loginData) as? [String: Any])
        let accessToken = try XCTUnwrap(loginPayload["accessToken"] as? String)

        var revokeRequest = URLRequest(url: try XCTUnwrap(URL(string: "\(baseURL)/auth/logout-all")))
        revokeRequest.httpMethod = "POST"
        revokeRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (_, revokeResponse) = try await URLSession.shared.data(for: revokeRequest)
        XCTAssertEqual((revokeResponse as? HTTPURLResponse)?.statusCode, 204, "The synthetic WEB session must revoke refresh sessions before the MOBILE access token expires")
    }

    @MainActor
    func testSyntheticFixtureLoginOpensSingleAuthorizedPortal() throws {
        let app = XCUIApplication()
        launch(app, scenario: "student", dashboardFixture: true)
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
                language: evidence.language,
                dashboardFixture: evidence.scenario == "student"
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

        XCTAssertFalse(app.staticTexts["studentDashboardStudentName"].isHittable)
        XCTAssertTrue(revealDashboardStudentName(in: app), "The Dashboard header must be reachable after the view preserves a bottom scroll offset")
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
        launch(app, scenario: "multi-role", dashboardFixture: true)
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
        ]

        let teacherApp = XCUIApplication()
        launch(teacherApp, scenario: "single")
        signInToFixture(teacherApp)
        XCTAssertTrue(teacherApp.buttons["portalContextMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(teacherApp.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Matemáticas sintéticas")).firstMatch.waitForExistence(timeout: 5))
        teacherApp.terminate()

        for (scenario, tabTitles) in expectedTabs {
            let app = XCUIApplication()
            launch(app, scenario: scenario, dashboardFixture: true)
            signInToFixture(app)
            XCTAssertTrue(app.buttons["portalContextMenu"].waitForExistence(timeout: 5))
            for title in tabTitles {
                XCTAssertTrue(
                    app.tabBars.buttons[title].waitForExistence(timeout: 5),
                    "Missing \(title) for fixture \(scenario)"
                )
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
            ("single", "teacherContextSelection", "teacher-context")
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

    private func setSyntheticProxyAvailability(baseURL: String, available: Bool) async throws {
        guard var components = URLComponents(string: baseURL),
              components.scheme == "http",
              components.host == "127.0.0.1",
              components.port != nil else {
            throw XCTSkip("The synthetic recovery control must remain on the run-owned loopback proxy")
        }
        components.path = available ? "/__test-controls__/online" : "/__test-controls__/offline"
        components.query = nil
        components.fragment = nil
        let endpoint = try XCTUnwrap(components.url)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 3
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204, "The run-owned loopback proxy control must acknowledge the requested state")
    }

    @MainActor
    private func revealDashboardStudentName(in app: XCUIApplication) -> Bool {
        let studentName = app.staticTexts["studentDashboardStudentName"]
        let scroll = app.scrollViews.containing(.staticText, identifier: "studentDashboardStudentName").firstMatch
        if !studentName.isHittable, scroll.exists {
            for _ in 0..<6 where !studentName.isHittable {
                scroll.swipeDown()
            }
        }
        return studentName.isHittable
    }

    @MainActor
    private func attachDashboardDiagnostic(_ app: XCUIApplication) -> String {
        let dashboardRootVisible = app.descendants(matching: .any)["studentDashboard"].exists
        let knownStates = [
            "studentDashboardLoading",
            "studentDashboardFailure",
            "studentDashboardEmpty",
        ]
        let visibleStates = knownStates.filter {
            app.descendants(matching: .any).matching(identifier: $0).firstMatch.exists
        }
        let contentScrollVisible = app.scrollViews
            .containing(.staticText, identifier: "studentDashboardStudentName")
            .firstMatch
            .exists
        let knownTabs = ["Inicio", "Horario", "Asignaturas", "Tareas", "Más"]
        let selectedTab = knownTabs.first { app.tabBars.buttons[$0].isSelected } ?? "unknown"
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "LS-SP01-DIAG-ios-dashboard-\(selectedTab)"
        attachment.lifetime = .keepAlways
        add(attachment)
        return "dashboard root visible=\(dashboardRootVisible), content scroll anchored by profile=\(contentScrollVisible), synthetic state identifiers=\(visibleStates), selected tab=\(selectedTab); diagnostic capture only"
    }

    @MainActor
    private func logoutLiveSessionIfPresent(_ app: XCUIApplication) -> Bool {
        let login = app.textFields["loginEmailField"]
        if login.exists { return true }
        let contextMenuIdentifier = app.descendants(matching: .any).matching(identifier: "portalContextMenu").firstMatch
        let contextMenuLabel = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Cambiar institución")
        ).firstMatch
        let contextMenu = contextMenuIdentifier.waitForExistence(timeout: 3)
            ? contextMenuIdentifier
            : contextMenuLabel
        guard contextMenu.waitForExistence(timeout: 5) else { return false }
        contextMenu.tap()
        let logout = app.buttons.matching(
            NSPredicate(format: "label == %@ OR label == %@", "Cerrar sesión", "Sign out")
        ).firstMatch
        guard logout.waitForExistence(timeout: 5) else { return false }
        logout.tap()
        return login.waitForExistence(timeout: 15)
    }

}

private final class PhysicalNetworkPathObserver: @unchecked Sendable {
    private static let maximumRecordedStatuses = 8
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.wokant.LuminoStudy.uitest.physical-path-observer")
    private let lock = NSLock()
    private var currentStatus: NWPath.Status?
    private var statusHistory: [String] = []

    private func hasStatus(_ status: NWPath.Status) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return currentStatus == status
    }

    func sanitizedStatusHistory() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return statusHistory
    }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            lock.lock()
            currentStatus = path.status
            let statusDescription: String
            switch path.status {
            case .satisfied:
                statusDescription = "satisfied"
            case .unsatisfied:
                statusDescription = "unsatisfied"
            case .requiresConnection:
                statusDescription = "requiresConnection"
            @unknown default:
                statusDescription = "unknown"
            }
            statusHistory.append(statusDescription)
            if statusHistory.count > Self.maximumRecordedStatuses {
                statusHistory.removeFirst(statusHistory.count - Self.maximumRecordedStatuses)
            }
            lock.unlock()
        }
        monitor.start(queue: queue)
    }

    func waitFor(_ status: NWPath.Status, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if hasStatus(status) { return true }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    deinit {
        monitor.cancel()
    }
}
