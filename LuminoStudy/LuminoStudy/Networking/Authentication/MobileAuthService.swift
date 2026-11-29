import Foundation

nonisolated protocol MobileAuthService: Sendable {
    func login(_ credentials: LoginCredentials) async throws -> MobileLoginResponseDTO
    func refresh(refreshToken: String) async throws -> RefreshResponseDTO
    func currentUser(accessToken: String) async throws -> AuthMeResponseDTO
    func logout(accessToken: String, refreshToken: String) async throws
    func logoutAll(accessToken: String) async throws
}

nonisolated struct MobileAuthRemoteService: MobileAuthService {
    private let httpClient: any HTTPClient

    init(httpClient: any HTTPClient) {
        self.httpClient = httpClient
    }

    func login(_ credentials: LoginCredentials) async throws -> MobileLoginResponseDTO {
        let body = MobileLoginRequestDTO(email: credentials.normalizedEmail, password: credentials.password)
        return try await httpClient.send(
            APIRequest(path: "auth/mobile/login", method: .post, body: try encode(body)),
            as: MobileLoginResponseDTO.self
        )
    }

    func refresh(refreshToken: String) async throws -> RefreshResponseDTO {
        let body = RefreshRequestDTO(refreshToken: refreshToken)
        return try await httpClient.send(
            APIRequest(path: "auth/refresh", method: .post, body: try encode(body)),
            as: RefreshResponseDTO.self
        )
    }

    func currentUser(accessToken: String) async throws -> AuthMeResponseDTO {
        try await httpClient.send(
            APIRequest(path: "auth/me", method: .get, bearerToken: accessToken),
            as: AuthMeResponseDTO.self
        )
    }

    func logout(accessToken: String, refreshToken: String) async throws {
        let body = RefreshRequestDTO(refreshToken: refreshToken)
        try await httpClient.send(
            APIRequest(
                path: "auth/logout",
                method: .post,
                body: try encode(body),
                bearerToken: accessToken
            )
        )
    }

    func logoutAll(accessToken: String) async throws {
        try await httpClient.send(
            APIRequest(path: "auth/logout-all", method: .post, bearerToken: accessToken)
        )
    }

    private func encode<Value: Encodable>(_ value: Value) throws -> Data {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            throw HTTPClientError.encoding
        }
    }
}
