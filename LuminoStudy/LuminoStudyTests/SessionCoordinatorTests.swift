import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct SessionCoordinatorTests {
    @Test func loginStoresOnlyRefreshTokenAndReturnsMobileProfile() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        let snapshot = try await coordinator.login(
            LoginCredentials(email: "student@example.edu", password: "synthetic-password")
        )

        #expect(snapshot.profile.email == "student@example.edu")
        #expect(snapshot.roles.map(\.role) == [.student])
        #expect(try store.read() == "refresh-synthetic")
        #expect(await coordinator.currentUser() == snapshot)
        #expect(await service.loginCallCount() == 1)
        #expect(await service.lastLoginEmail() == "student@example.edu")
    }

    @Test func loginRejectsPasswordsShorterThanOpenAPIConstraintBeforeRequest() async throws {
        let service = FakeMobileAuthService()
        let coordinator = makeCoordinator(service: service, tokenStore: InMemoryRefreshTokenStore())

        do {
            _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "short"))
            Issue.record("Password shorter than 12 characters should be rejected")
        } catch let error as AuthenticationError {
            #expect(error == .validation)
        }
        #expect(await service.loginCallCount() == 0)
    }

    @Test func wrongCredentialsMapToGenericAuthenticationFailure() async throws {
        let service = FakeMobileAuthService(loginError: HTTPClientError.http(statusCode: 401, error: nil))
        let coordinator = makeCoordinator(service: service, tokenStore: InMemoryRefreshTokenStore())

        do {
            _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
            Issue.record("Expected invalid credentials")
        } catch let error as AuthenticationError {
            #expect(error == .invalidCredentials)
            #expect(error.localizedDescription.contains("No pudimos validar"))
        }
    }

    @Test func networkFailureDuringNewLoginKeepsExistingSession() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        await service.setLoginError(.networkUnavailable)

        do {
            _ = try await coordinator.login(LoginCredentials(email: "teacher@example.edu", password: "synthetic-password"))
            Issue.record("Expected a connectivity error")
        } catch let error as AuthenticationError {
            #expect(error == .networkUnavailable)
        }

        #expect(try store.read() == "refresh-synthetic")
        #expect(await coordinator.currentUser()?.profile.email == "student@example.edu")
    }

    @Test func unauthorizedProfileAfterLoginClearsIssuedSession() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        await service.setCurrentUserError(.http(statusCode: 401, error: nil))

        do {
            _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
            Issue.record("Expected an unauthorized profile response")
        } catch let error as AuthenticationError {
            #expect(error == .sessionExpired)
        }

        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func inactiveProfileAfterLoginClearsAndRevokesIssuedSession() async throws {
        let service = FakeMobileAuthService()
        await service.setCurrentUserStatus("INACTIVE")
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        do {
            _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
            Issue.record("Expected inactive profile rejection")
        } catch let error as AuthenticationError {
            #expect(error == .unauthorized)
        }

        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
        #expect(await service.mobileLogoutCallCount() == 1)
        #expect(await service.lastMobileLogoutRefreshToken() == "refresh-synthetic")
    }

    @Test func authMeMapsAllMobileRolesAndRejectsAdministrativeRoles() throws {
        let schoolId = "123e4567-e89b-12d3-a456-426614174002"
        let membership = SessionMembershipDTO(
            schoolId: schoolId,
            status: "ACTIVE",
            school: SessionSchoolDTO(id: schoolId, name: "Synthetic School", isActive: true)
        )
        let allowed = AuthMeResponseDTO(
            id: "123e4567-e89b-12d3-a456-426614174001",
            email: "mobile-user@example.edu",
            firstName: "Synthetic",
            lastName: "User",
            phone: nil,
            status: "ACTIVE",
            memberships: [membership],
            userRoles: ["STUDENT", "GUARDIAN", "TEACHER"].map {
                SessionRoleDTO(role: $0, schoolId: schoolId)
            }
        )

        let snapshot = try allowed.makeSnapshot(expiresIn: "opaque")
        #expect(snapshot.roles.map(\.role) == [.student, .guardian, .teacher])

        for administrativeRole in ["SCHOOL_ADMIN", "SUPER_ADMIN"] {
            let rejected = AuthMeResponseDTO(
                id: allowed.id,
                email: allowed.email,
                firstName: allowed.firstName,
                lastName: allowed.lastName,
                phone: nil,
                status: "ACTIVE",
                memberships: [membership],
                userRoles: [SessionRoleDTO(role: administrativeRole, schoolId: schoolId)]
            )
            #expect(throws: AuthenticationError.invalidSessionScope) {
                try rejected.makeSnapshot(expiresIn: "opaque")
            }
        }
    }

    @Test func contextRevalidationQueriesAuthMeAndPreservesSessionOnForbiddenResponse() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(
            LoginCredentials(email: "student@example.edu", password: "synthetic-password")
        )
        await service.setCurrentUserError(.http(statusCode: 403, error: nil))

        do {
            _ = try await coordinator.revalidateAuthorizedContext()
            Issue.record("Expected the backend to deny the stale context")
        } catch let error as AuthenticationError {
            #expect(error == .contextNotAuthorized)
        }

        #expect(await coordinator.currentUser() != nil)
        #expect(try store.read() == "refresh-synthetic")
    }

    @Test func contextRevalidationClearsSessionAfterUnauthorizedAuthMeResponse() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(
            LoginCredentials(email: "student@example.edu", password: "synthetic-password")
        )
        await service.setCurrentUserError(.http(statusCode: 401, error: nil))

        do {
            _ = try await coordinator.revalidateAuthorizedContext()
            Issue.record("Expected the expired session to be rejected")
        } catch let error as AuthenticationError {
            #expect(error == .sessionExpired)
        }

        #expect(await coordinator.currentUser() == nil)
        #expect(try store.read() == nil)
    }

    @Test func contextRevalidationRevokesSessionWhenProfileIsInactive() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(
            LoginCredentials(email: "student@example.edu", password: "synthetic-password")
        )
        await service.setCurrentUserStatus("INACTIVE")

        do {
            _ = try await coordinator.revalidateAuthorizedContext()
            Issue.record("Expected an inactive account to lose its session")
        } catch let error as AuthenticationError {
            #expect(error == .unauthorized)
        }

        #expect(await coordinator.currentUser() == nil)
        #expect(try store.read() == nil)
        #expect(await service.mobileLogoutCallCount() == 1)
    }

    @Test func concurrentRestoreRequestsShareOneRefreshAndPersistRotatedToken() async throws {
        let service = FakeMobileAuthService(refreshDelayNanoseconds: 80_000_000)
        let store = InMemoryRefreshTokenStore(token: "refresh-old-synthetic")
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        async let first = coordinator.restoreSession()
        async let second = coordinator.restoreSession()
        let snapshots = try await [first, second]

        #expect(snapshots.allSatisfy { $0?.profile.email == "student@example.edu" })
        #expect(await service.refreshCallCount() == 1)
        #expect(try store.read() == "refresh-rotated-synthetic")
    }

    @Test func connectivityErrorDuringRestorePreservesRefreshToken() async throws {
        let service = FakeMobileAuthService(refreshError: HTTPClientError.networkUnavailable)
        let store = InMemoryRefreshTokenStore(token: "refresh-retained-synthetic")
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        do {
            _ = try await coordinator.restoreSession()
            Issue.record("Expected network failure")
        } catch let error as AuthenticationError {
            #expect(error == .networkUnavailable)
        }

        #expect(try store.read() == "refresh-retained-synthetic")
    }

    @Test func inactiveProfileDuringRestoreClearsAndRevokesRotatedSession() async throws {
        let service = FakeMobileAuthService()
        await service.setCurrentUserStatus("INACTIVE")
        let store = InMemoryRefreshTokenStore(token: "refresh-old-synthetic")
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        do {
            _ = try await coordinator.restoreSession()
            Issue.record("Expected inactive restored profile rejection")
        } catch let error as AuthenticationError {
            #expect(error == .unauthorized)
        }

        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
        #expect(await service.mobileLogoutCallCount() == 1)
        #expect(await service.lastMobileLogoutRefreshToken() == "refresh-rotated-synthetic")
    }

    @Test func revokedRefreshClearsLocalSession() async throws {
        let service = FakeMobileAuthService(refreshError: HTTPClientError.http(statusCode: 401, error: nil))
        let store = InMemoryRefreshTokenStore(token: "refresh-revoked-synthetic")
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        do {
            let restored = try await coordinator.restoreSession()
            #expect(restored == nil)
        } catch let error as AuthenticationError {
            #expect(error == .sessionExpired)
        }
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func transientRefreshFailurePreservesAuthenticatedSession() async throws {
        let service = FakeMobileAuthService(refreshError: .networkUnavailable)
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        let snapshot = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let accessToken = try await coordinator.validAccessToken()

        do {
            _ = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: accessToken)
            Issue.record("Expected the transient refresh error to propagate")
        } catch let error as AuthenticationError {
            #expect(error == .networkUnavailable)
        }

        #expect(await coordinator.currentUser() == snapshot)
        #expect(try store.read() == "refresh-synthetic")
        #expect(try await coordinator.validAccessToken() == accessToken)
        #expect(await service.refreshCallCount() == 1)
        #expect(await service.logoutAllCallCount() == 0)
    }

    @Test func timedOutRefreshPreservesAuthenticatedSession() async throws {
        let service = FakeMobileAuthService(refreshError: .timedOut)
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        let snapshot = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let accessToken = try await coordinator.validAccessToken()

        do {
            _ = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: accessToken)
            Issue.record("Expected refresh timeout to propagate")
        } catch let error as AuthenticationError {
            #expect(error == .timedOut)
        }

        #expect(await coordinator.currentUser() == snapshot)
        #expect(try store.read() == "refresh-synthetic")
        #expect(try await coordinator.validAccessToken() == accessToken)
        #expect(await service.refreshCallCount() == 1)
        #expect(await service.logoutAllCallCount() == 0)
    }

    @Test func rateLimitedRefreshPreservesAuthenticatedSession() async throws {
        let service = FakeMobileAuthService(refreshError: .http(statusCode: 429, error: nil))
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        let snapshot = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let accessToken = try await coordinator.validAccessToken()

        do {
            _ = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: accessToken)
            Issue.record("Expected rate-limited refresh to propagate")
        } catch let error as AuthenticationError {
            #expect(error == .rateLimited)
        }

        #expect(await coordinator.currentUser() == snapshot)
        #expect(try store.read() == "refresh-synthetic")
        #expect(try await coordinator.validAccessToken() == accessToken)
        #expect(await service.refreshCallCount() == 1)
        #expect(await service.logoutAllCallCount() == 0)
    }

    @Test func serverFailureDuringRefreshPreservesAuthenticatedSession() async throws {
        let service = FakeMobileAuthService(refreshError: .http(statusCode: 503, error: nil))
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        let snapshot = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let accessToken = try await coordinator.validAccessToken()

        do {
            _ = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: accessToken)
            Issue.record("Expected server refresh failure to propagate")
        } catch let error as AuthenticationError {
            #expect(error == .server(statusCode: 503))
        }

        #expect(await coordinator.currentUser() == snapshot)
        #expect(try store.read() == "refresh-synthetic")
        #expect(try await coordinator.validAccessToken() == accessToken)
        #expect(await service.refreshCallCount() == 1)
        #expect(await service.logoutAllCallCount() == 0)
    }

    @Test func rejectedRefreshClearsInMemoryAndPersistedSession() async throws {
        let service = FakeMobileAuthService(refreshError: .http(statusCode: 401, error: nil))
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let accessToken = try await coordinator.validAccessToken()

        do {
            _ = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: accessToken)
            Issue.record("Expected a revoked refresh token to expire the session")
        } catch let error as AuthenticationError {
            #expect(error == .sessionExpired)
        }

        #expect(await coordinator.currentUser() == nil)
        #expect(try store.read() == nil)
    }

    @Test func refreshInvalidationPropagatesSecureStorageFailure() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let accessToken = try await coordinator.validAccessToken()
        store.setDeleteFailure(true)

        do {
            try await coordinator.invalidateSession(ifAccessToken: accessToken)
            Issue.record("Expected secure storage deletion to fail visibly")
        } catch let error as AuthenticationError {
            #expect(error == .secureStorage)
        }

        #expect(await coordinator.currentUser() == nil)
        #expect(try store.read() == "refresh-synthetic")
    }

    @Test func unauthorizedRequestCoordinatesOneRefreshAndIgnoresStaleUnauthorizedResponse() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        let rejectedToken = try await coordinator.validAccessToken()

        let refreshedToken = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: rejectedToken)
        let reusedToken = try await coordinator.refreshAccessToken(afterUnauthorizedAccessToken: rejectedToken)
        try await coordinator.invalidateSession(ifAccessToken: rejectedToken)

        #expect(refreshedToken == "access-refreshed-synthetic")
        #expect(reusedToken == refreshedToken)
        #expect(await service.refreshCallCount() == 1)
        #expect(await coordinator.currentUser() != nil)
        #expect(try store.read() == "refresh-rotated-synthetic")

        try await coordinator.invalidateSession(ifAccessToken: refreshedToken)
        #expect(await coordinator.currentUser() == nil)
        #expect(try store.read() == nil)
    }

    @Test func logoutDuringRefreshPreventsLateRefreshFromRestoringSession() async throws {
        let service = FakeMobileAuthService(blockRefresh: true)
        let store = InMemoryRefreshTokenStore(token: "refresh-race-synthetic")
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        let deletionSignal = AsyncSignal()
        store.onDelete = { Task { await deletionSignal.signal() } }

        let restoreTask = Task { try await coordinator.restoreSession() }
        await service.waitForRefreshToStart()
        let logoutTask = Task { try await coordinator.logout() }
        await deletionSignal.wait()
        await service.releaseRefresh()
        try await logoutTask.value

        do {
            _ = try await restoreTask.value
            Issue.record("A refresh superseded by logout must not restore a session")
        } catch let error as AuthenticationError {
            #expect(error == .sessionSuperseded || error == .cancelled)
        }

        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
        #expect(await service.mobileLogoutCallCount() == 1)
        #expect(await service.lastMobileLogoutRefreshToken() == "refresh-race-synthetic")
    }

    @Test func identityChangeDuringRefreshPreventsLateTokenOverwrite() async throws {
        let service = FakeMobileAuthService(blockRefresh: true)
        let store = InMemoryRefreshTokenStore(token: "refresh-old-synthetic")
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        let restoreTask = Task { try await coordinator.restoreSession() }
        await service.waitForRefreshToStart()

        let teacherSession = try await coordinator.login(
            LoginCredentials(email: "teacher@example.edu", password: "synthetic-password")
        )
        #expect(teacherSession.profile.email == "teacher@example.edu")
        #expect(try store.read() == "refresh-synthetic")

        await service.releaseRefresh()
        do {
            _ = try await restoreTask.value
            Issue.record("A refresh superseded by a new identity must not replace its token")
        } catch let error as AuthenticationError {
            #expect(error == .sessionSuperseded || error == .cancelled)
        }

        #expect(try store.read() == "refresh-synthetic")
        #expect(await coordinator.currentUser()?.profile.email == "teacher@example.edu")
        #expect(await service.refreshCallCount() == 1)
    }

    @Test func loginResponseArrivingAfterLogoutIsRevokedCompensatorily() async throws {
        let service = FakeMobileAuthService(blockLogin: true)
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)

        let loginTask = Task {
            try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        }
        await service.waitForLoginToStart()
        try await coordinator.logout()
        await service.releaseLogin()

        do {
            _ = try await loginTask.value
            Issue.record("Login superseded by logout must not establish a session")
        } catch let error as AuthenticationError {
            #expect(error == .sessionSuperseded)
        }
        #expect(await service.mobileLogoutCallCount() == 1)
        #expect(await service.lastMobileLogoutRefreshToken() == "refresh-synthetic")
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func logoutWithExpiredAccessTokenDoesNotRefreshAndUsesMobileEndpoint() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: store,
            pendingLogoutStore: InMemoryPendingMobileLogoutStore(),
            clock: { clock.now }
        )
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        clock.advance(by: 16 * 60)

        try await coordinator.logout()

        #expect(await service.refreshCallCount() == 0)
        #expect(await service.mobileLogoutCallCount() == 1)
        #expect(await service.lastMobileLogoutRefreshToken() == "refresh-synthetic")
        #expect(try store.read() == nil)
    }

    @Test func offlineLogoutClosesLocallyQueuesSeparatelyAndRetriesIdempotently() async throws {
        let service = FakeMobileAuthService(mobileLogoutError: .networkUnavailable)
        let activeStore = InMemoryRefreshTokenStore()
        let pendingStore = InMemoryPendingMobileLogoutStore()
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: activeStore,
            pendingLogoutStore: pendingStore,
            clock: { clock.now }
        )
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        do {
            try await coordinator.logout()
            Issue.record("Expected local logout with queued remote revocation")
        } catch let error as AuthenticationError {
            #expect(error == .logoutRevocationPending)
        }

        #expect(await coordinator.currentUser() == nil)
        #expect(try activeStore.read() == nil)
        #expect(try pendingStore.pending(now: clock.now).map(\.refreshToken) == ["refresh-synthetic"])
        #expect(await service.refreshTokensUsed().isEmpty)

        await service.setMobileLogoutError(nil)
        clock.advance(by: 3)
        await coordinator.retryPendingMobileLogouts()
        await coordinator.retryPendingMobileLogouts()

        #expect(await service.refreshTokensUsed().isEmpty)
        #expect(try pendingStore.pending(now: clock.now).isEmpty)
        #expect(await service.mobileLogoutCallCount() == 2)
    }

    @Test func repeatedLogoutDoesNotReuseOrResendAnAlreadyClearedActiveSession() async throws {
        let service = FakeMobileAuthService()
        let coordinator = makeCoordinator(service: service, tokenStore: InMemoryRefreshTokenStore())
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        try await coordinator.logout()
        try await coordinator.logout()

        #expect(await service.mobileLogoutCallCount() == 1)
        #expect(await service.refreshCallCount() == 0)
        #expect(await service.refreshTokensUsed().isEmpty)
    }

    @Test func logoutPreservesActiveSessionWhenRevocationQueueCannotAcceptToken() async throws {
        let service = FakeMobileAuthService()
        let activeStore = InMemoryRefreshTokenStore()
        let pendingStore = InMemoryPendingMobileLogoutStore()
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: activeStore,
            pendingLogoutStore: pendingStore
        )
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        for index in 0..<KeychainPendingMobileLogoutStore.maximumEntries {
            try pendingStore.enqueue(refreshToken: "pending-refresh-\(index)-synthetic", now: Date())
        }

        do {
            try await coordinator.logout()
            Issue.record("Logout must fail safely when its revocation token cannot be queued")
        } catch let error as AuthenticationError {
            #expect(error == .secureStorage)
        }

        #expect(await coordinator.currentUser() != nil)
        #expect(try activeStore.read() == "refresh-synthetic")
        #expect(await service.mobileLogoutCallCount() == 0)
    }

    @Test func restoreNeverUsesPendingRefreshTokenForAuthentication() async throws {
        let service = FakeMobileAuthService()
        let activeStore = InMemoryRefreshTokenStore(token: "queued-refresh-synthetic")
        let pendingStore = InMemoryPendingMobileLogoutStore()
        try pendingStore.enqueue(refreshToken: "queued-refresh-synthetic", now: Date())
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: activeStore,
            pendingLogoutStore: pendingStore
        )

        let snapshot = try await coordinator.restoreSession()

        #expect(snapshot == nil)
        #expect(await service.refreshCallCount() == 0)
        #expect(await service.refreshTokensUsed().isEmpty)
        #expect(try activeStore.read() == nil)
    }

    @Test func restoreWaitsWhileAnotherLogoutIsQueuedWithoutAuthenticatingQueueToken() async throws {
        let service = FakeMobileAuthService(mobileLogoutError: .networkUnavailable)
        let activeStore = InMemoryRefreshTokenStore(token: "active-refresh-synthetic")
        let pendingStore = InMemoryPendingMobileLogoutStore()
        try pendingStore.enqueue(refreshToken: "other-device-refresh-synthetic", now: Date())
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: activeStore,
            pendingLogoutStore: pendingStore
        )

        let snapshot = try await coordinator.restoreSession()

        #expect(snapshot == nil)
        #expect(await service.refreshCallCount() == 0)
        #expect(await service.refreshTokensUsed().isEmpty)
        #expect(try activeStore.read() == "active-refresh-synthetic")
        #expect(try pendingStore.pending(now: Date()).map(\.refreshToken) == ["other-device-refresh-synthetic"])
    }

    @Test func protectedAccessTokenRefreshesBeforeExpirySingleFlight() async throws {
        let service = FakeMobileAuthService()
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: InMemoryRefreshTokenStore(),
            pendingLogoutStore: InMemoryPendingMobileLogoutStore(),
            clock: { clock.now }
        )
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        #expect(try await coordinator.validAccessToken() == "access-synthetic")
        clock.advance(by: 14 * 60)

        async let first = coordinator.validAccessToken()
        async let second = coordinator.validAccessToken()
        let accessTokens = try await [first, second]

        #expect(accessTokens == ["access-refreshed-synthetic", "access-refreshed-synthetic"])
        #expect(await service.refreshCallCount() == 1)
        #expect(await service.refreshTokensUsed() == ["refresh-synthetic"])
    }

    @Test func revokedRefreshOnAccessRenewalClearsLocalSession() async throws {
        let service = FakeMobileAuthService(refreshError: .http(statusCode: 401, error: nil))
        let activeStore = InMemoryRefreshTokenStore()
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_700_000_000))
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: activeStore,
            pendingLogoutStore: InMemoryPendingMobileLogoutStore(),
            clock: { clock.now }
        )
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        clock.advance(by: 14 * 60)

        do {
            _ = try await coordinator.validAccessToken()
            Issue.record("A revoked refresh token must not renew the access token")
        } catch let error as AuthenticationError {
            #expect(error == .sessionExpired)
        }
        #expect(try activeStore.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func accessTokenDurationParsesDocumentedServerUnits() {
        #expect(MobileAccessTokenDuration.parse("15m") == 900)
        #expect(MobileAccessTokenDuration.parse("0.5 sec") == nil)
        #expect(MobileAccessTokenDuration.parse("1.5 sec") == nil)
        #expect(MobileAccessTokenDuration.parse("0.5 year") == 15_778_800)
        #expect(MobileAccessTokenDuration.parse(".5 sec") == nil)
        #expect(MobileAccessTokenDuration.parse("2 days") == 172_800)
        #expect(MobileAccessTokenDuration.parse("forever") == nil)
        #expect(MobileAccessTokenDuration.parse("15m2s") == nil)
        #expect(MobileAccessTokenDuration.parse("9007199254740992 sec") == nil)
    }

    @Test func pendingLogoutQueueExpiresAndCapsEntries() throws {
        let store = KeychainPendingMobileLogoutStore(service: "com.wokant.LuminoStudy.tests.\(UUID().uuidString)")
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let id = try store.enqueue(refreshToken: "refresh-expiring-synthetic", now: now)
        #expect(try store.pending(now: now).map(\.id) == [id])
        #expect(try store.pending(now: now.addingTimeInterval(24 * 60 * 60)).isEmpty)

        for index in 0..<KeychainPendingMobileLogoutStore.maximumEntries {
            try store.enqueue(refreshToken: "refresh-cap-\(index)-synthetic", now: now)
        }
        #expect(throws: PendingMobileLogoutQueueError.capacityReached) {
            try store.enqueue(refreshToken: "refresh-over-capacity-synthetic", now: now)
        }
        _ = try store.pending(now: now.addingTimeInterval(24 * 60 * 60))
    }

    @Test func logoutAllIsExplicitlyNoContentAndDoesNotNeedRefreshBody() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        try await coordinator.logoutAll()

        #expect(await service.logoutAllCallCount() == 1)
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func logoutAllFallsBackToInMemoryAccessTokenWhenRefreshFails() async throws {
        let service = FakeMobileAuthService(refreshError: HTTPClientError.timedOut)
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        try await coordinator.logoutAll()

        #expect(await service.refreshCallCount() == 1)
        #expect(await service.logoutAllCallCount() == 1)
        #expect(await service.lastLogoutAllAccessToken() == "access-synthetic")
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func loginWaitsUntilLogoutAllRequestCompletes() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = makeCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
        await service.blockLogoutAllRequests()

        let logoutAllTask = Task { try await coordinator.logoutAll() }
        await service.waitForLogoutAllToStart()
        let loginTask = Task {
            try await coordinator.login(LoginCredentials(email: "teacher@example.edu", password: "synthetic-password"))
        }
        await Task.yield()
        #expect(await service.loginCallCount() == 1)

        await service.releaseLogoutAll()
        try await logoutAllTask.value
        let snapshot = try await loginTask.value
        #expect(snapshot.profile.email == "teacher@example.edu")
        #expect(await service.loginCallCount() == 2)
        #expect(await service.logoutAllCallCount() == 1)
    }

    private func makeCoordinator(
        service: FakeMobileAuthService,
        tokenStore: InMemoryRefreshTokenStore
    ) -> SessionCoordinator {
        SessionCoordinator(
            service: service,
            tokenStore: tokenStore,
            pendingLogoutStore: InMemoryPendingMobileLogoutStore()
        )
    }
}

nonisolated final class InMemoryRefreshTokenStore: RefreshTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?
    private var deleteFailure = false
    var onDelete: (@Sendable () -> Void)?

    init(token: String? = nil) {
        self.token = token
    }

    func read() throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    func save(_ token: String) throws {
        lock.lock()
        defer { lock.unlock() }
        self.token = token
    }

    func delete() throws {
        lock.lock()
        guard !deleteFailure else {
            lock.unlock()
            throw KeychainTokenStoreError.deleteFailed(-1)
        }
        token = nil
        let observer = onDelete
        lock.unlock()
        observer?()
    }

    func setDeleteFailure(_ value: Bool) {
        lock.lock()
        deleteFailure = value
        lock.unlock()
    }
}

nonisolated final class InMemoryPendingMobileLogoutStore: PendingMobileLogoutStore, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [PendingMobileLogout] = []

    func pending(now: Date) throws -> [PendingMobileLogout] {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.expiresAt <= now }
        return entries
    }

    func enqueue(refreshToken: String, now: Date) throws -> UUID {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.expiresAt <= now }
        if let entry = entries.first(where: { $0.refreshToken == refreshToken }) {
            return entry.id
        }
        guard entries.count < KeychainPendingMobileLogoutStore.maximumEntries else {
            throw PendingMobileLogoutQueueError.capacityReached
        }
        let id = UUID()
        entries.append(PendingMobileLogout(
            id: id,
            refreshToken: refreshToken,
            expiresAt: now.addingTimeInterval(KeychainPendingMobileLogoutStore.retention),
            retryCount: 0,
            nextAttemptAt: now
        ))
        return id
    }

    func recordFailure(id: UUID, now: Date) throws -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        guard let index = entries.firstIndex(where: { $0.id == id && $0.expiresAt > now }) else {
            throw PendingMobileLogoutQueueError.entryExpired
        }
        entries[index].retryCount += 1
        let delay = min(300, pow(2, Double(min(entries[index].retryCount, 9))))
        entries[index].nextAttemptAt = now.addingTimeInterval(delay)
        return delay
    }

    func remove(id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.id == id }
    }
}

private final class MutableTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date

    init(_ value: Date) {
        self.value = value
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        value.addTimeInterval(interval)
        lock.unlock()
    }
}

private actor AsyncSignal {
    private var signaled = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func signal() {
        signaled = true
        let activeWaiters = waiters
        waiters.removeAll()
        activeWaiters.forEach { $0.resume() }
    }

    func wait() async {
        guard !signaled else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

private actor FakeMobileAuthService: MobileAuthService {
    private var loginCount = 0
    private var refreshCount = 0
    private var logoutAllCount = 0
    private var mobileLogoutCount = 0
    private var latestEmail: String?
    private var loginError: HTTPClientError?
    private var currentUserError: HTTPClientError?
    private var mobileLogoutError: HTTPClientError?
    private let refreshError: HTTPClientError?
    private let refreshDelayNanoseconds: UInt64
    private let blockRefresh: Bool
    private var blockLogin: Bool
    private var blockLogoutAll = false
    private var refreshWaiter: CheckedContinuation<RefreshResponseDTO, Error>?
    private var refreshStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var loginWaiter: CheckedContinuation<MobileLoginResponseDTO, Error>?
    private var loginStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var logoutAllWaiter: CheckedContinuation<Void, Never>?
    private var logoutAllStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var mobileLogoutTokens: [String] = []
    private var refreshTokens: [String] = []
    private var logoutAllAccessToken: String?
    private var userResponse: AuthMeResponseDTO
    private var userStatus = "ACTIVE"

    init(
        loginError: HTTPClientError? = nil,
        refreshError: HTTPClientError? = nil,
        mobileLogoutError: HTTPClientError? = nil,
        refreshDelayNanoseconds: UInt64 = 0,
        blockRefresh: Bool = false,
        blockLogin: Bool = false
    ) {
        self.loginError = loginError
        self.refreshError = refreshError
        self.mobileLogoutError = mobileLogoutError
        self.refreshDelayNanoseconds = refreshDelayNanoseconds
        self.blockRefresh = blockRefresh
        self.blockLogin = blockLogin
        self.userResponse = Self.defaultUserResponse
    }

    func login(_ credentials: LoginCredentials) async throws -> MobileLoginResponseDTO {
        loginCount += 1
        latestEmail = credentials.normalizedEmail
        loginStartWaiters.forEach { $0.resume() }
        loginStartWaiters.removeAll()
        if let loginError { throw loginError }
        if blockLogin {
            return try await withCheckedThrowingContinuation { continuation in
                loginWaiter = continuation
            }
        }
        return Self.defaultLoginResponse
    }

    func releaseLogin() {
        loginWaiter?.resume(returning: Self.defaultLoginResponse)
        loginWaiter = nil
        blockLogin = false
    }

    func waitForLoginToStart() async {
        if loginCount > 0 { return }
        await withCheckedContinuation { continuation in
            loginStartWaiters.append(continuation)
        }
    }

    private static var defaultLoginResponse: MobileLoginResponseDTO {
        return MobileLoginResponseDTO(
            accessToken: "access-synthetic",
            refreshToken: "refresh-synthetic",
            expiresIn: "15m",
            sessionScope: .mobile
        )
    }

    func refresh(refreshToken: String) async throws -> RefreshResponseDTO {
        refreshCount += 1
        refreshTokens.append(refreshToken)
        refreshStartWaiters.forEach { $0.resume() }
        refreshStartWaiters.removeAll()

        if blockRefresh {
            let response = try await withCheckedThrowingContinuation { continuation in
                refreshWaiter = continuation
            }
            return response
        }
        if refreshDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: refreshDelayNanoseconds)
        }
        if let refreshError { throw refreshError }
        return RefreshResponseDTO(
            accessToken: "access-refreshed-synthetic",
            refreshToken: "refresh-rotated-synthetic",
            expiresIn: "15m",
            sessionId: "123e4567-e89b-12d3-a456-426614174000",
            sessionScope: .mobile
        )
    }

    func currentUser(accessToken: String) async throws -> AuthMeResponseDTO {
        if let currentUserError { throw currentUserError }
        let email = latestEmail ?? "student@example.edu"
        return Self.userResponse(email: email, roles: userResponse.userRoles, status: userStatus)
    }

    func mobileLogout(refreshToken: String) async throws {
        mobileLogoutCount += 1
        mobileLogoutTokens.append(refreshToken)
        if let mobileLogoutError { throw mobileLogoutError }
    }

    func logoutAll(accessToken: String) async throws {
        logoutAllCount += 1
        logoutAllAccessToken = accessToken
        logoutAllStartWaiters.forEach { $0.resume() }
        logoutAllStartWaiters.removeAll()
        if blockLogoutAll {
            await withCheckedContinuation { continuation in
                logoutAllWaiter = continuation
            }
        }
    }

    func loginCallCount() -> Int { loginCount }
    func refreshCallCount() -> Int { refreshCount }
    func logoutAllCallCount() -> Int { logoutAllCount }
    func mobileLogoutCallCount() -> Int { mobileLogoutCount }
    func lastLoginEmail() -> String? { latestEmail }
    func lastMobileLogoutRefreshToken() -> String? { mobileLogoutTokens.last }
    func lastLogoutAllAccessToken() -> String? { logoutAllAccessToken }
    func refreshTokensUsed() -> [String] { refreshTokens }

    func setLoginError(_ error: HTTPClientError?) { loginError = error }
    func setCurrentUserError(_ error: HTTPClientError?) { currentUserError = error }
    func setCurrentUserStatus(_ status: String) { userStatus = status }
    func setMobileLogoutError(_ error: HTTPClientError?) { mobileLogoutError = error }

    func blockLogoutAllRequests() {
        blockLogoutAll = true
    }

    func waitForLogoutAllToStart() async {
        if logoutAllCount > 0 { return }
        await withCheckedContinuation { continuation in
            logoutAllStartWaiters.append(continuation)
        }
    }

    func releaseLogoutAll() {
        blockLogoutAll = false
        logoutAllWaiter?.resume()
        logoutAllWaiter = nil
    }

    func waitForRefreshToStart() async {
        if refreshCount > 0 { return }
        await withCheckedContinuation { continuation in
            refreshStartWaiters.append(continuation)
        }
    }

    func releaseRefresh() {
        refreshWaiter?.resume(returning: RefreshResponseDTO(
            accessToken: "access-late-synthetic",
            refreshToken: "refresh-late-synthetic",
            expiresIn: "900s",
            sessionId: "123e4567-e89b-12d3-a456-426614174000",
            sessionScope: .mobile
        ))
        refreshWaiter = nil
    }

    private static var defaultUserResponse: AuthMeResponseDTO {
        userResponse(email: "student@example.edu", roles: [
            SessionRoleDTO(role: "STUDENT", schoolId: "123e4567-e89b-12d3-a456-426614174002")
        ])
    }

    private static func userResponse(email: String, roles: [SessionRoleDTO], status: String = "ACTIVE") -> AuthMeResponseDTO {
        AuthMeResponseDTO(
            id: "123e4567-e89b-12d3-a456-426614174001",
            email: email,
            firstName: "Synthetic",
            lastName: "Student",
            phone: nil,
            status: status,
            memberships: [
                SessionMembershipDTO(
                    schoolId: "123e4567-e89b-12d3-a456-426614174002",
                    status: "ACTIVE",
                    school: SessionSchoolDTO(
                        id: "123e4567-e89b-12d3-a456-426614174002",
                        name: "Synthetic School",
                        isActive: true
                    )
                )
            ],
            userRoles: roles
        )
    }
}
