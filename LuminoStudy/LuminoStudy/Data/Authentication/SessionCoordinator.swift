import Foundation

actor SessionCoordinator: AuthenticationRepository {
    private struct RefreshFlight {
        let id: UUID
        let generation: UInt64
        let task: Task<RefreshResponseDTO, Error>
    }

    private let service: any MobileAuthService
    private let tokenStore: any RefreshTokenStore
    private let pendingLogoutStore: any PendingMobileLogoutStore
    private let clock: @Sendable () -> Date
    private var generation: UInt64 = 0
    private var loginAttemptGeneration: UInt64 = 0
    private var accessToken: String?
    private var userSnapshot: AuthenticatedUserSnapshot?
    private var refreshFlight: RefreshFlight?
    private var pendingLogoutAttempts: Set<UUID> = []
    private var pendingRetryTask: Task<Void, Never>?
    private var logoutBarrierCount = 0
    private var logoutWaiters: [CheckedContinuation<Void, Never>] = []

    private var accessTokenRefreshAt: Date?

    init(
        service: any MobileAuthService,
        tokenStore: any RefreshTokenStore,
        pendingLogoutStore: any PendingMobileLogoutStore = KeychainPendingMobileLogoutStore(),
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.service = service
        self.tokenStore = tokenStore
        self.pendingLogoutStore = pendingLogoutStore
        self.clock = clock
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
            let tokenTiming: AccessTokenTiming
            do {
                tokenTiming = try Self.accessTokenTiming(expiresIn: tokens.expiresIn, now: clock())
            } catch {
                await revokeOrQueue(refreshToken: tokens.refreshToken)
                throw error
            }

            generation &+= 1
            refreshFlight?.task.cancel()
            refreshFlight = nil
            let sessionGeneration = generation

            do {
                try tokenStore.save(tokens.refreshToken)
            } catch {
                await revokeOrQueue(refreshToken: tokens.refreshToken)
                throw AuthenticationError.secureStorage
            }
            accessToken = tokens.accessToken
            accessTokenRefreshAt = tokenTiming.refreshAt

            let response: AuthMeResponseDTO
            do {
                response = try await service.currentUser(accessToken: tokens.accessToken)
            } catch let error as HTTPClientError {
                if isUnauthorized(error), sessionGeneration == generation {
                    _ = clearSession(incrementGeneration: true)
                    await revokeOrQueue(refreshToken: tokens.refreshToken)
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
        await waitForLogoutBarrier()
        if let userSnapshot, accessToken != nil {
            return userSnapshot
        }
        let pendingLogouts: [PendingMobileLogout]
        do {
            pendingLogouts = try pendingLogoutStore.pending(now: clock())
        } catch {
            throw AuthenticationError.secureStorage
        }
        let storedRefreshToken: String?
        do {
            storedRefreshToken = try tokenStore.read()
        } catch {
            throw AuthenticationError.secureStorage
        }
        guard let storedRefreshToken else {
            return nil
        }
        if !pendingLogouts.isEmpty {
            if pendingLogouts.contains(where: { $0.refreshToken == storedRefreshToken }) {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
            }
            Task { await retryPendingMobileLogouts() }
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

    /// Refreshes the authenticated profile from `/auth/me` before a local
    /// institution or role selection is committed. The backend remains the
    /// authority; this method never treats a locally selected context as access.
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot {
        await waitForLogoutBarrier()
        guard let existingSnapshot = userSnapshot else {
            throw AuthenticationError.noActiveSession
        }

        let operationGeneration = generation
        let bearerToken = try await validAccessToken()
        try ensureCurrent(operationGeneration)

        let response: AuthMeResponseDTO
        do {
            response = try await service.currentUser(accessToken: bearerToken)
        } catch let error as HTTPClientError {
            if isUnauthorized(error), operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
                throw AuthenticationError.sessionExpired
            }
            if case .http(statusCode: 403, error: _) = error {
                throw AuthenticationError.contextNotAuthorized
            }
            throw error.authenticationError()
        } catch is CancellationError {
            throw AuthenticationError.cancelled
        } catch {
            throw AuthenticationError.networkUnavailable
        }

        try ensureCurrent(operationGeneration)
        do {
            let refreshedSnapshot = try response.makeSnapshot(expiresIn: existingSnapshot.expiresIn)
            try ensureCurrent(operationGeneration)
            userSnapshot = refreshedSnapshot
            return refreshedSnapshot
        } catch let error as AuthenticationError {
            if (error == .invalidSessionScope || error == .unauthorized), operationGeneration == generation {
                let storedRefreshToken: String?
                do {
                    storedRefreshToken = try tokenStore.read()
                } catch {
                    storedRefreshToken = nil
                }
                if let storedRefreshToken {
                    try await discardRejectedSession(
                        refreshToken: storedRefreshToken,
                        expectedGeneration: operationGeneration
                    )
                } else if !clearSession(incrementGeneration: true) {
                    throw AuthenticationError.secureStorage
                }
            }
            throw error
        }
    }

    func validAccessToken() async throws -> String {
        try Task.checkCancellation()
        guard let accessToken else {
            throw AuthenticationError.noActiveSession
        }
        if let accessTokenRefreshAt, clock() < accessTokenRefreshAt {
            return accessToken
        }

        let operationGeneration = generation
        do {
            let tokens = try await refreshTokens()
            try ensureCurrent(operationGeneration)
            try Task.checkCancellation()
            return tokens.accessToken
        } catch let error as AuthenticationError where error == .sessionExpired {
            if operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
            }
            throw error
        }
    }

    /// Coordinates one forced refresh after the server rejects the current bearer.
    /// If another request already rotated it, reuse that token instead of refreshing twice.
    func refreshAccessToken(afterUnauthorizedAccessToken rejectedToken: String) async throws -> String {
        await waitForLogoutBarrier()
        guard let accessToken else { throw AuthenticationError.sessionExpired }
        guard accessToken == rejectedToken else { return accessToken }

        let operationGeneration = generation
        do {
            let tokens = try await refreshTokens()
            try ensureCurrent(operationGeneration)
            try Task.checkCancellation()
            return tokens.accessToken
        } catch let error as AuthenticationError {
            if error == .sessionExpired, operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
            }
            throw error
        } catch let error as HTTPClientError {
            let authenticationError = error.authenticationError(refreshing: true)
            if authenticationError == .sessionExpired, operationGeneration == generation {
                guard clearSession(incrementGeneration: true) else {
                    throw AuthenticationError.secureStorage
                }
            }
            throw authenticationError
        } catch is KeychainTokenStoreError {
            throw AuthenticationError.secureStorage
        } catch is CancellationError {
            throw AuthenticationError.cancelled
        } catch {
            throw AuthenticationError.networkUnavailable
        }
    }

    func invalidateSession(ifAccessToken rejectedToken: String) async throws {
        guard accessToken == rejectedToken else { return }
        guard clearSession(incrementGeneration: true) else {
            throw AuthenticationError.secureStorage
        }
    }

    func logout() async throws {
        beginLogoutBarrier()
        defer { finishLogoutBarrier() }
        let oldRefreshToken: String?
        do {
            oldRefreshToken = try tokenStore.read()
        } catch {
            _ = clearSession(incrementGeneration: true)
            throw AuthenticationError.secureStorage
        }
        guard let oldRefreshToken else {
            clearSessionInMemory(incrementGeneration: true)
            let storageCleared = deleteStoredRefreshToken()
            guard storageCleared else {
                throw AuthenticationError.secureStorage
            }
            await retryPendingMobileLogouts()
            return
        }

        // Keep the active session intact when its refresh token cannot be durably
        // transferred to the revocation queue. Clearing it here would make an
        // offline logout impossible to retry (for example, when the queue is full).
        let queuedID: UUID
        do {
            queuedID = try pendingLogoutStore.enqueue(refreshToken: oldRefreshToken, now: clock())
        } catch {
            throw AuthenticationError.secureStorage
        }
        clearSessionInMemory(incrementGeneration: true)
        let storageCleared = deleteStoredRefreshToken()
        pendingLogoutAttempts.insert(queuedID)
        defer {
            pendingLogoutAttempts.remove(queuedID)
        }

        do {
            try await service.mobileLogout(refreshToken: oldRefreshToken)
            try pendingLogoutStore.remove(id: queuedID)
        } catch {
            guard storageCleared else { throw AuthenticationError.secureStorage }
            guard shouldQueueMobileLogout(after: error) else {
                try? pendingLogoutStore.remove(id: queuedID)
                throw authenticationError(for: error, refreshing: false)
            }
            let delay = (try? pendingLogoutStore.recordFailure(id: queuedID, now: clock())) ?? 30
            schedulePendingLogoutRetry(after: delay)
            throw AuthenticationError.logoutRevocationPending
        }
        guard storageCleared else { throw AuthenticationError.secureStorage }
    }

    func retryPendingMobileLogouts() async {
        let now = clock()
        guard let pending = try? pendingLogoutStore.pending(now: now) else { return }
        let dueEntries = pending.filter { $0.nextAttemptAt <= now }
        for entry in dueEntries {
            guard !Task.isCancelled else { return }
            guard pendingLogoutAttempts.insert(entry.id).inserted else { continue }
            do {
                try await service.mobileLogout(refreshToken: entry.refreshToken)
                try pendingLogoutStore.remove(id: entry.id)
            } catch {
                pendingLogoutAttempts.remove(entry.id)
                // The endpoint is idempotent. Retain the token until a later network
                // recovery notification or until its strict local TTL expires.
                let delay = (try? pendingLogoutStore.recordFailure(id: entry.id, now: clock())) ?? 30
                schedulePendingLogoutRetry(after: delay)
                return
            }
            pendingLogoutAttempts.remove(entry.id)
        }
        if let nextAttempt = pending
            .filter({ $0.nextAttemptAt > now })
            .map(\.nextAttemptAt)
            .min() {
            schedulePendingLogoutRetry(after: nextAttempt.timeIntervalSince(now))
        }
    }

    private func schedulePendingLogoutRetry(after delay: TimeInterval) {
        guard pendingRetryTask == nil else { return }
        let delay = max(1, delay)
        pendingRetryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            await self?.pendingLogoutRetryDidFire()
        }
    }

    private func pendingLogoutRetryDidFire() async {
        pendingRetryTask = nil
        await retryPendingMobileLogouts()
    }

    private func shouldQueueMobileLogout(after error: Error) -> Bool {
        if error is CancellationError { return true }
        guard let error = error as? HTTPClientError else { return true }
        switch error {
        case .networkUnavailable, .timedOut, .cancelled:
            return true
        case .http(let statusCode, _):
            return statusCode == 429 || (500..<600).contains(statusCode)
        default:
            return false
        }
    }

    private static let accessTokenRenewalLeeway: TimeInterval = 60

    private struct AccessTokenTiming {
        let expiresAt: Date
        let refreshAt: Date
    }

    private static func accessTokenTiming(expiresIn: String, now: Date) throws -> AccessTokenTiming {
        guard let duration = MobileAccessTokenDuration.parse(expiresIn), duration > 0 else {
            throw AuthenticationError.malformedResponse
        }
        let expiresAt = now.addingTimeInterval(duration)
        let leeway = min(accessTokenRenewalLeeway, duration * 0.1)
        return AccessTokenTiming(expiresAt: expiresAt, refreshAt: expiresAt.addingTimeInterval(-leeway))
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
            let tokenTiming: AccessTokenTiming
            do {
                tokenTiming = try Self.accessTokenTiming(expiresIn: tokens.expiresIn, now: clock())
            } catch {
                _ = clearSession(incrementGeneration: true)
                await revokeOrQueue(refreshToken: tokens.refreshToken)
                throw error
            }

            do {
                try tokenStore.save(tokens.refreshToken)
            } catch {
                _ = clearSession(incrementGeneration: true)
                throw AuthenticationError.secureStorage
            }
            accessToken = tokens.accessToken
            accessTokenRefreshAt = tokenTiming.refreshAt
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

    /// Used only for account-wide logout, whose legacy contract requires Bearer.
    /// Per-device mobile logout never refreshes and uses the bearer-free endpoint.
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
    /// a newer session, and revocation is queued before the remote attempt.
    private func discardRejectedSession(
        refreshToken rejectedRefreshToken: String,
        expectedGeneration: UInt64
    ) async throws {
        try ensureCurrent(expectedGeneration)
        let storageCleared = clearSession(incrementGeneration: true)
        await revokeOrQueue(refreshToken: rejectedRefreshToken)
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
        clearSessionInMemory(incrementGeneration: incrementGeneration, cancelRefresh: cancelRefresh)
        return deleteStoredRefreshToken()
    }

    private func clearSessionInMemory(incrementGeneration: Bool, cancelRefresh: Bool = true) {
        if incrementGeneration {
            generation &+= 1
        }
        if cancelRefresh {
            refreshFlight?.task.cancel()
        }
        refreshFlight = nil
        accessToken = nil
        accessTokenRefreshAt = nil
        userSnapshot = nil
    }

    private func deleteStoredRefreshToken() -> Bool {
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
        await revokeOrQueue(refreshToken: tokens.refreshToken)
    }

    private func revokeOrQueue(refreshToken: String) async {
        let queuedID = try? pendingLogoutStore.enqueue(refreshToken: refreshToken, now: clock())
        if let queuedID, !pendingLogoutAttempts.insert(queuedID).inserted {
            return
        }
        do {
            try await service.mobileLogout(refreshToken: refreshToken)
            if let queuedID { try? pendingLogoutStore.remove(id: queuedID) }
        } catch {
            if let queuedID {
                if shouldQueueMobileLogout(after: error) {
                    let delay = (try? pendingLogoutStore.recordFailure(id: queuedID, now: clock())) ?? 30
                    schedulePendingLogoutRetry(after: delay)
                } else {
                    try? pendingLogoutStore.remove(id: queuedID)
                }
            }
        }
        if let queuedID { pendingLogoutAttempts.remove(queuedID) }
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

nonisolated enum MobileAccessTokenDuration {
    static func parse(_ value: String) -> TimeInterval? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let amountText = String(normalized.prefix { $0.isNumber || $0 == "." })
        let unit = normalized.dropFirst(amountText.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !amountText.isEmpty,
              amountText.filter({ $0 == "." }).count <= 1,
              amountText.first?.isNumber == true,
              amountText.last?.isNumber == true,
              amountText.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789.").contains($0) }),
              let amount = Double(amountText), amount.isFinite, amount > 0 else {
            return nil
        }

        let multiplier: TimeInterval
        switch unit {
        case "ms", "msec", "msecs", "millisecond", "milliseconds": multiplier = 0.001
        case "s", "sec", "secs", "second", "seconds": multiplier = 1
        case "m", "min", "mins", "minute", "minutes": multiplier = 60
        case "h", "hr", "hrs", "hour", "hours": multiplier = 3_600
        case "d", "day", "days": multiplier = 86_400
        case "w", "week", "weeks": multiplier = 604_800
        case "y", "yr", "yrs", "year", "years": multiplier = 31_557_600
        default: return nil
        }

        let duration = amount * multiplier
        let maximumSafeInteger = 9_007_199_254_740_991.0
        return duration.isFinite && duration > 0 && duration.rounded(.towardZero) == duration
            && duration <= maximumSafeInteger ? duration : nil
    }
}
