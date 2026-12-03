import Foundation

nonisolated struct MobileUserProfile: Decodable, Equatable, Sendable {
    let id: String
    let email: String
    let firstName: String
    let lastName: String
    let phone: String?
    let status: String
}

nonisolated struct MobileSchool: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let isActive: Bool
}

nonisolated struct MobileMembership: Decodable, Equatable, Sendable {
    let schoolId: String
    let status: String
    let school: MobileSchool
}

nonisolated struct MobileRoleAssignment: Equatable, Sendable {
    let role: MobileRole
    let schoolId: String
}

nonisolated struct AuthenticatedUserSnapshot: Equatable, Sendable {
    let profile: MobileUserProfile
    let memberships: [MobileMembership]
    let roles: [MobileRoleAssignment]
    let expiresIn: String
}

nonisolated protocol AuthenticationRepository: Sendable {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot
    func restoreSession() async throws -> AuthenticatedUserSnapshot?
    func currentUser() async -> AuthenticatedUserSnapshot?
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot
    func validAccessToken() async throws -> String
    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String
    func invalidateSession(ifAccessToken token: String) async throws
    func logout() async throws
    func logoutAll() async throws
}

extension AuthenticationRepository {
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot {
        throw AuthenticationError.noActiveSession
    }

    func validAccessToken() async throws -> String {
        throw AuthenticationError.noActiveSession
    }

    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String {
        try await validAccessToken()
    }

    func invalidateSession(ifAccessToken token: String) async throws {}
}

nonisolated enum AuthenticationError: Error, LocalizedError, Equatable, Sendable {
    case invalidCredentials
    case validation
    case unauthorized
    case rateLimited
    case server(statusCode: Int)
    case networkUnavailable
    case timedOut
    case malformedResponse
    case invalidSessionScope
    case contextNotAuthorized
    case sessionExpired
    case sessionSuperseded
    case noActiveSession
    case secureStorage
    case cancelled
    case logoutRevocationPending

    var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            "No pudimos validar tus credenciales. Revisa los datos e inténtalo de nuevo."
        case .validation:
            "Revisa los datos ingresados e inténtalo de nuevo."
        case .unauthorized, .sessionExpired:
            "Tu sesión terminó. Inicia sesión de nuevo."
        case .rateLimited:
            "Se alcanzó el límite de intentos. Espera un momento e inténtalo de nuevo."
        case .server:
            "El servicio no está disponible en este momento. Inténtalo más tarde."
        case .networkUnavailable:
            "No pudimos conectar con el servicio. Revisa tu conexión."
        case .timedOut:
            "La solicitud tardó demasiado. Inténtalo de nuevo."
        case .malformedResponse:
            "Recibimos una respuesta no válida del servicio."
        case .invalidSessionScope:
            "La sesión recibida no tiene el alcance móvil permitido."
        case .contextNotAuthorized:
            "Tu institución o perfil ya no está autorizado. Selecciona una opción vigente o vuelve a intentarlo."
        case .sessionSuperseded:
            "La sesión cambió mientras se procesaba la solicitud. Vuelve a intentarlo."
        case .noActiveSession:
            "No hay una sesión activa. Inicia sesión de nuevo."
        case .secureStorage:
            "No fue posible proteger la sesión en este dispositivo."
        case .cancelled:
            "La solicitud fue cancelada."
        case .logoutRevocationPending:
            "La sesión se cerró en este dispositivo. La revocación pendiente se reintentará al recuperar conexión."
        }
    }
}
