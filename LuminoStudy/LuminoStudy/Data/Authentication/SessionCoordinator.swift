import Foundation

actor SessionCoordinator: AuthenticationRepository {
    private struct RefreshFlight {
        let id: UUID
        let generation: UInt64
        let task: Task<RefreshResponseDTO, Error>
    }

    private let service: any MobileAuthService
    private let tokenStore: any RefreshTokenStore
    private var generation: UInt64 = 0
    private var loginAttemptGeneration: UInt64 = 0
    private var accessToken: String?
    private var userSnapshot: AuthenticatedUserSnapshot?
    private var refreshFlight: RefreshFlight?
    private var logoutBarrierCount = 0
    private var logoutWaiters: [CheckedContinuation<Void, Never>] = []

    init(service: any MobileAuthService, tokenStore: any RefreshTokenStore) {
        self.service = service
        self.tokenStore = tokenStore
    }

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        guard LoginInputValidation.passwordError(for: credentials.password) == nil,
              LoginInputValidation.emailError(for: credentials.email) == nil else {
            throw AuthenticationError.validation
        }
        await waitForLogoutBarrier()
        try Task.checkCancellation()

        loginAttemptGeneration &+= 1
        let loginAttempt = loginAttemptGeneration
        let operationGeneration = generation
        do {
            let tokens = try await service.login(credentials)
            do {
                try ensureCurrent(operationGeneration)
                try ensureLoginAttempt(loginAttempt)
            } catch {
                await revokeSupersededLogin(tokens)
                throw error
            }
            guard tokens.sessionScope == .mobile else {
                throw AuthenticationError.invalidSessionScope
            }

            generation &+= 1
            refreshFlight?.task.cancel()
            refreshFlight = nil
            let sessionGeneration = generation

            do {
                try tokenStore.save(tokens.refreshToken)
            } catch {
                try? await service.logout(accessToken: tokens.accessToken, refreshToken: tokens.refreshToken)
                throw AuthenticationError.secureStorage
            }
            accessToken = tokens.accessToken

            let response: AuthMeResponseDTO
            do {
                response = try await service.currentUser(accessToken: tokens.accessToken)
            } catch let error as HTTPClientError {
                if isUnauthorized(error), sessionGeneration == generation {
                    _ = clearSession(incrementGeneration: true)
                    try? await service.logout(accessToken: tokens.accessToken, refreshToken: tokens.refreshToken)
                    throw AuthenticationError.sessionExpired
                }
                throw error
            }
            try ensureCurrent(sessionGeneration)
            let snapshot: AuthenticatedUserSnapshot
            do {
                snapshot = try response.makeSnapshot(expiresIn: tokens.expiresIn)
            } catch let error as AuthenticationError {
                try await discardRejectedSession(
                    accessToken: tokens.accessToken,
                    refreshToken: tokens.refreshToken,
                    expectedGeneration: sessionGeneration
                )
                throw error
            }
            userSnapshot = snapshot
            return snapshot
        } catch let error as AuthenticationError {
            throw error
        } catch let error as HTTPClientError {
            throw isUnauthorized(error) ? AuthenticationError.invalidCredentials : error.authenticationError()
        } catch is CancellationError {
            throw AuthenticationError.cancelled
        } catch {
            throw AuthenticationError.networkUnavailable
        }
    }

    func restoreSession() async throws -> AuthenticatedUserSnapshot? {
        if let userSnapshot, accessToken != nil {
            return userSnapshot
        }
        let storedRefreshToken: String?
        do {
            storedRefreshToken = try tokenStore.read()
        } catch {
            throw AuthenticationError.secureStorage
        }
        guard storedRefreshToken != nil else {
            return nil
        }

        let operationGeneration = generation
        do {
            let tokens = try await refreshTokens()
            try ensureCurrent(operationGeneration)
            let response: AuthMeResponseDTO
            do {
                response = try await service.currentUser(accessToken: tokens.accessToken)
            } catch let error as HTTPClientError where isUnauthorized(error) {
                try await discardRejectedSession(
                    accessToken: tokens.accessToken,
                    refreshToken: tokens.refreshToken,
                    expectedGeneration: operationGeneration
                )
                return nil
            }
            try ensureCurrent(operationGeneration)
            let snapshot: AuthenticatedUserSnapshot
            do {
                snapshot = try response.makeSnapshot(expiresIn: tokens.expiresIn)
            } catch let error as AuthenticationError {
                try await discardRejectedSession(
                    accessToken: tokens.accessToken,
                    refreshToken: tokens.refreshToken,
                    expectedGeneration: operationGeneration
                )
                throw error
            }
            userSnapshot = snapshot
            return snapshot
        } catch let error as AuthenticationError {
            if error == .sessionExpired, operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
                return nil
            }
            if error == .invalidSessionScope, operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
            }
            throw error
        } catch let error as HTTPClientError {
            if isUnauthorized(error), operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
                return nil
            }
            throw error.authenticationError(refreshing: true)
        } catch is CancellationError {
            throw AuthenticationError.cancelled
        } catch {
            throw AuthenticationError.networkUnavailable
        }
    }

    func currentUser() async -> AuthenticatedUserSnapshot? {
        userSnapshot
    }

    func logout() async throws {
        beginLogoutBarrier()
        defer { finishLogoutBarrier() }
        let activeRefreshFlight = refreshFlight
        let oldAccessToken = accessToken
        let oldRefreshToken: String?
        do {
            oldRefreshToken = try tokenStore.read()
        } catch {
            _ = clearSession(incrementGeneration: true, cancelRefresh: false)
            throw AuthenticationError.secureStorage
        }
        let storageCleared = clearSession(incrementGeneration: true, cancelRefresh: false)

        let refreshed = try await refreshedTokensForRevocation(
            activeFlight: activeRefreshFlight,
            refreshToken: oldRefreshToken
        )
        let effectiveAccessToken = refreshed?.accessToken ?? oldAccessToken
        let effectiveRefreshToken = refreshed?.refreshToken ?? oldRefreshToken

        guard let effectiveAccessToken, let effectiveRefreshToken else {
            guard storageCleared else {
                throw AuthenticationError.secureStorage
            }
            return
        }
        var remoteError: AuthenticationError?
        do {
            try await service.logout(accessToken: effectiveAccessToken, refreshToken: effectiveRefreshToken)
        } catch let error as HTTPClientError {
            remoteError = error.authenticationError()
        } catch {
            remoteError = .networkUnavailable
        }
        guard storageCleared else {
            throw AuthenticationError.secureStorage
        }
        if let remoteError {
            throw remoteError
        }
    }

    func logoutAll() async throws {
        beginLogoutBarrier()
        defer { finishLogoutBarrier() }
        let activeRefreshFlight = refreshFlight
        let oldAccessToken = accessToken
        let oldRefreshToken: String?
        let refreshTokenReadFailed: Bool
        do {
            oldRefreshToken = try tokenStore.read()
            refreshTokenReadFailed = false
        } catch {
            oldRefreshToken = nil
            refreshTokenReadFailed = true
        }
        let storageCleared = clearSession(incrementGeneration: true, cancelRefresh: false)
        // logout-all requires only a Bearer token, so use the in-memory access token
        // if Keychain cannot return a refresh token or refresh cannot rotate it.
        // The endpoint is still attempted with the old access token when available.
        var refreshed: RefreshResponseDTO?
        var refreshError: AuthenticationError?
        if !refreshTokenReadFailed {
            do {
                refreshed = try await refreshedTokensForRevocation(
                    activeFlight: activeRefreshFlight,
                    refreshToken: oldRefreshToken
                )
            } catch let error as AuthenticationError {
                refreshError = error
            } catch {
                refreshError = .networkUnavailable
            }
        }
        let effectiveAccessToken = refreshed?.accessToken ?? oldAccessToken

        guard let effectiveAccessToken else {
            guard storageCleared else {
                throw AuthenticationError.secureStorage
            }
            if let refreshError {
                throw refreshError
            }
            throw AuthenticationError.noActiveSession
        }
        var remoteError: AuthenticationError?
        do {
            try await service.logoutAll(accessToken: effectiveAccessToken)
        } catch let error as HTTPClientError {
            remoteError = error.authenticationError()
        } catch {
            remoteError = .networkUnavailable
        }
        guard storageCleared else {
            throw AuthenticationError.secureStorage
        }
        if let remoteError {
            throw remoteError
        }
    }

    private func refreshTokens() async throws -> RefreshResponseDTO {
        let operationGeneration = generation
        let flight: RefreshFlight

        if let currentFlight = refreshFlight, currentFlight.generation == operationGeneration {
            flight = currentFlight
        } else {
            guard let refreshToken = try tokenStore.read() else {
                throw AuthenticationError.sessionExpired
            }
            let id = UUID()
            let service = self.service
            let task = Task.detached(priority: .userInitiated) {
                try await service.refresh(refreshToken: refreshToken)
            }
            flight = RefreshFlight(id: id, generation: operationGeneration, task: task)
            refreshFlight = flight
        }

        do {
            let tokens = try await flight.task.value
            try ensureCurrent(operationGeneration)
            try verifyMobileScope(tokens.sessionScope)
            guard UUID(uuidString: tokens.sessionId) != nil else {
                throw AuthenticationError.malformedResponse
            }

            do {
                try tokenStore.save(tokens.refreshToken)
            } catch {
                _ = clearSession(incrementGeneration: true)
                throw AuthenticationError.secureStorage
            }
            accessToken = tokens.accessToken
            if refreshFlight?.id == flight.id {
                refreshFlight = nil
            }
            return tokens
        } catch {
            if operationGeneration == generation {
                if isUnauthorized(error) {
                    if refreshFlight?.id == flight.id {
                        refreshFlight = nil
                    }
                    throw AuthenticationError.sessionExpired
                }
                if refreshFlight?.id == flight.id {
                    refreshFlight = nil
                }
            }
            throw error
        }
    }

    /// `expiresIn` is deliberately treated as opaque. Rotating the session before a
    /// revocation guarantees that logout sends the current access and refresh pair.
    /// The local session is already cleared before this method is called.
    private func refreshedTokensForRevocation(
        activeFlight: RefreshFlight?,
        refreshToken: String?
    ) async throws -> RefreshResponseDTO? {
        guard let refreshToken else { return nil }
        let tokens: RefreshResponseDTO
        if let activeFlight {
            do {
                tokens = try await activeFlight.task.value
            } catch {
                throw authenticationError(for: error, refreshing: true)
            }
        } else {
            do {
                tokens = try await service.refresh(refreshToken: refreshToken)
            } catch let error as HTTPClientError {
                throw error.authenticationError(refreshing: true)
            } catch is CancellationError {
                throw AuthenticationError.cancelled
            } catch {
                throw AuthenticationError.networkUnavailable
            }
        }
        try verifyMobileScope(tokens.sessionScope)
        guard UUID(uuidString: tokens.sessionId) != nil else {
            throw AuthenticationError.malformedResponse
        }
        return tokens
    }

    private func verifyMobileScope(_ scope: MobileSessionScopeDTO) throws {
        guard scope == .mobile else {
            guard clearSession(incrementGeneration: true) else {
                throw AuthenticationError.secureStorage
            }
            throw AuthenticationError.invalidSessionScope
        }
    }

    /// Fail closed when the server grants tokens but `/auth/me` rejects the account
    /// or its mobile memberships. Cleanup is generation guarded so it cannot erase
    /// a newer session, and revocation is best effort after local credentials clear.
    private func discardRejectedSession(
        accessToken rejectedAccessToken: String,
        refreshToken rejectedRefreshToken: String,
        expectedGeneration: UInt64
    ) async throws {
        try ensureCurrent(expectedGeneration)
        let storageCleared = clearSession(incrementGeneration: true)
        try? await service.logout(accessToken: rejectedAccessToken, refreshToken: rejectedRefreshToken)
        guard storageCleared else {
            throw AuthenticationError.secureStorage
        }
    }

    private func ensureCurrent(_ expectedGeneration: UInt64) throws {
        guard generation == expectedGeneration else {
            throw AuthenticationError.sessionSuperseded
        }
    }

    private func ensureLoginAttempt(_ expectedAttempt: UInt64) throws {
        guard loginAttemptGeneration == expectedAttempt else {
            throw AuthenticationError.sessionSuperseded
        }
    }

    @discardableResult
    private func clearSession(incrementGeneration: Bool, cancelRefresh: Bool = true) -> Bool {
        if incrementGeneration {
            generation &+= 1
        }
        if cancelRefresh {
            refreshFlight?.task.cancel()
        }
        refreshFlight = nil
        accessToken = nil
        userSnapshot = nil
        do {
            try tokenStore.delete()
            return true
        } catch {
            return false
        }
    }

    private func isUnauthorized(_ error: Error) -> Bool {
        guard let error = error as? HTTPClientError,
              case .http(let statusCode, _) = error else {
            return false
        }
        return statusCode == 401
    }

    private func authenticationError(for error: Error, refreshing: Bool) -> AuthenticationError {
        if let error = error as? HTTPClientError {
            return error.authenticationError(refreshing: refreshing)
        }
        if error is CancellationError {
            return .cancelled
        }
        if let error = error as? AuthenticationError {
            return error
        }
        return .networkUnavailable
    }

    private func revokeSupersededLogin(_ tokens: MobileLoginResponseDTO) async {
        guard tokens.sessionScope == .mobile else { return }
        try? await service.logout(accessToken: tokens.accessToken, refreshToken: tokens.refreshToken)
    }

    private func waitForLogoutBarrier() async {
        guard logoutBarrierCount > 0 else { return }
        await withCheckedContinuation { continuation in
            logoutWaiters.append(continuation)
        }
    }

    private func beginLogoutBarrier() {
        logoutBarrierCount += 1
    }

    private func finishLogoutBarrier() {
        logoutBarrierCount = max(0, logoutBarrierCount - 1)
        guard logoutBarrierCount == 0 else { return }
        let waiters = logoutWaiters
        logoutWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}
