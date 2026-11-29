import Foundation

struct LoginCredentials: Equatable, Sendable {
    let email: String
    let password: String

    nonisolated var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

enum MobileRole: String, CaseIterable, Sendable {
    case student = "STUDENT"
    case guardian = "GUARDIAN"
    case teacher = "TEACHER"

    var displayName: String {
        switch self {
        case .student: "Estudiante"
        case .guardian: "Acudiente"
        case .teacher: "Profesor"
        }
    }
}

enum DemoLoginResult: Equatable, Sendable {
    case accepted(role: MobileRole)
    case rejected
}

protocol LoginRepository: Sendable {
    func authenticate(_ credentials: LoginCredentials) async -> DemoLoginResult
}

protocol StartupRepository: Sendable {
    func resolveInitialRoute() async -> AppRoute
}

enum LoginInputValidation {
    static func emailError(for email: String) -> String? {
        let value = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2,
              !parts[0].isEmpty,
              parts[1].contains("."),
              !parts[1].hasPrefix("."),
              !parts[1].hasSuffix(".") else {
            return "Escribe un correo electrónico válido."
        }
        return nil
    }

    static func passwordError(for password: String) -> String? {
        password.isEmpty ? "Escribe tu contraseña." : nil
    }
}
