import XCTest

@MainActor
final class TaskJourneyLiveUITests: XCTestCase {
    private let app = XCUIApplication()

    private struct Context: Decodable {
        struct Credential: Decodable {
            let email: String
            let password: String
        }
        let studentId: String
        let title: String
        let answer: String
        let feedback: String
        let score: String
        let credentials: [String: Credential]
    }

    private enum JourneyError: Error { case missingConfiguration, missingElement }

    func testAuthenticatedTaskJourney() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let base = environment["LUMINO_MOBILE_TEST_BASE_URL"],
              URL(string: base)?.host == "127.0.0.1",
              let raw = environment["LUMINO_TASK_E2E_CONTEXT"],
              let data = raw.data(using: .utf8) else { throw JourneyError.missingConfiguration }
        let context = try JSONDecoder().decode(Context.self, from: data)
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_CO"]
        app.launchEnvironment["LUMINO_API_BASE_URL"] = base
        app.launchEnvironment["LUMINO_API_ENVIRONMENT"] = "development"
        app.launch()
        defer { app.terminate() }
        if !app.textFields["loginEmailField"].waitForExistence(timeout: 5) {
            try signOut()
        }

        try signIn(context.credentials["teacher"])
        try tap("Matemáticas", contains: true)
        try tap("Tareas docentes")
        try tap("Crear tarea")
        try fill(app.textFields["Título"], context.title)
        try fill(app.textFields["Puntaje máximo"], "5")
        try tap("Guardar")
        try tap("Continuar")
        try tap(context.title, contains: true)
        try tap("Editar tarea")
        let publish = app.switches["Publicar tarea"]
        guard publish.waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        let previous = publish.value as? String ?? ""
        publish.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let changed = NSPredicate { _, _ in (publish.value as? String ?? "") != previous }
        guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 5) == .completed
        else { throw JourneyError.missingElement }
        try tap("Guardar")
        try tap("Continuar")
        try signOut()

        try signIn(context.credentials["student"])
        try tap("Tareas")
        try tap(context.title, contains: true)
        try fill(app.textViews["Respuesta en texto"], context.answer)
        try tap("Enviar entrega")
        try requireText(context.answer)
        try signOut()

        try signIn(context.credentials["teacher"])
        try tap("Matemáticas", contains: true)
        try tap("Tareas docentes")
        try tap(context.title, contains: true)
        try tap("Consultar entregas")
        try tap("Synthetic Student", contains: true)
        try requireText(context.answer)
        try tap("Calificar entrega")
        try fill(app.textFields["Puntaje"], context.score)
        try fillEditable("Retroalimentación", context.feedback)
        try tap("Guardar calificación")
        try tap("Continuar")
        try signOut()

        try signIn(context.credentials["student"])
        try tap("Tareas")
        try tap(context.title, contains: true)
        try requireText(context.feedback)
        try signOut()

        try signIn(context.credentials["guardian"])
        let child = app.buttons["guardianChild-\(context.studentId)"]
        guard child.waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        child.tap()
        let tasks = app.buttons["guardianOpen-tasks"]
        guard tasks.waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        if !tasks.isHittable { app.swipeUp() }
        tasks.tap()
        try tap(context.title, contains: true)
        try requireText(context.feedback)
        try signOut()

        try signIn(context.credentials["other"])
        try tap("Tareas")
        try requireText("Sin tareas")
        XCTAssertFalse(app.staticTexts[context.title].exists)
        try signOut()
    }

    private func signIn(_ credential: Context.Credential?) throws {
        guard let credential else { throw JourneyError.missingConfiguration }
        let email = app.textFields["loginEmailField"]
        guard email.waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        email.tap()
        if let previous = email.value as? String {
            email.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        email.typeText(credential.email)
        guard email.value as? String == credential.email else { throw JourneyError.missingElement }
        try fill(app.secureTextFields["loginPasswordField"], credential.password)
        app.buttons["loginSubmitButton"].tap()
        let institution = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "institutionOption-")).firstMatch
        let menu = app.buttons["portalContextMenu"]
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline && !menu.exists && !app.buttons["guardianChildSelectionScreen"].exists &&
                !app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "guardianChild-")).firstMatch.exists {
            if institution.exists { institution.tap() }
            let role = credential.email.hasPrefix("teacher.") ? "TEACHER" :
                credential.email.hasPrefix("guardian.") ? "GUARDIAN" : "STUDENT"
            let roleButton = app.buttons["roleOption-" + role]
            if roleButton.exists { roleButton.tap() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        let child = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "guardianChild-")).firstMatch
        if !(menu.exists || child.exists) {
            let status = app.staticTexts["loginStatusMessage"]
            if status.exists { print("Login status: \(status.label)") }
            print("Login field visible: \(app.textFields["loginEmailField"].exists)")
            throw JourneyError.missingElement
        }
    }

    private func signOut() throws {
        let menu = app.buttons["portalContextMenu"]
        for _ in 0..<8 {
            if app.buttons["guardianLogoutButton"].exists {
                let logout = app.buttons["guardianLogoutButton"]
                if !logout.isHittable { app.swipeUp() }
                logout.tap()
                guard app.textFields["loginEmailField"].waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
                app.terminate()
                app.launch()
                return
            }
            if menu.exists { break }
            let back = app.navigationBars.buttons.firstMatch
            guard back.exists else { break }
            back.tap()
        }
        guard menu.waitForExistence(timeout: 10) else { throw JourneyError.missingElement }
        menu.tap()
        try tap("Cerrar sesión")
        guard app.textFields["loginEmailField"].waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        app.terminate()
        app.launch()
    }

    private func fillEditable(_ label: String, _ value: String) throws {
        let field = app.textFields[label]
        let editor = app.textViews[label]
        if field.waitForExistence(timeout: 3) { try fill(field, value) }
        else { try fill(editor, value) }
    }

    private func fill(_ element: XCUIElement, _ value: String) throws {
        guard element.waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        element.tap()
        element.typeText(value)
    }

    private func tap(_ label: String, contains: Bool = false) throws {
        let predicate = NSPredicate(format: contains ? "label CONTAINS %@" : "label == %@", label)
        let element = app.descendants(matching: .any).matching(predicate).firstMatch
        guard element.waitForExistence(timeout: 20) else { throw JourneyError.missingElement }
        if !element.isHittable {
            for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        }
        element.tap()
    }

    private func requireText(_ label: String) throws {
        guard app.staticTexts[label].waitForExistence(timeout: 30) else { throw JourneyError.missingElement }
    }
}
