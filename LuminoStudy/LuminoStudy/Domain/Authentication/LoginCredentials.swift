import Foundation

nonisolated struct LoginCredentials: Equatable, Sendable {
    let email: String
    let password: String

    nonisolated var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

nonisolated enum MobileRole: String, CaseIterable, Codable, Sendable {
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

protocol StartupRepository: Sendable {
    func resolveInitialRoute() async -> AppRoute
}

nonisolated enum LoginInputValidation {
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
        if password.isEmpty {
            return "Escribe tu contraseña."
        }
        return password.count < 12 ? "La contraseña debe tener al menos 12 caracteres." : nil
    }
}
