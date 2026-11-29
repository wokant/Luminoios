import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct SessionCoordinatorTests {
    @Test func loginStoresOnlyRefreshTokenAndReturnsMobileProfile() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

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
        let coordinator = SessionCoordinator(service: service, tokenStore: InMemoryRefreshTokenStore())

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
        let coordinator = SessionCoordinator(service: service, tokenStore: InMemoryRefreshTokenStore())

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
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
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
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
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
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

        do {
            _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))
            Issue.record("Expected inactive profile rejection")
        } catch let error as AuthenticationError {
            #expect(error == .unauthorized)
        }

        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
        #expect(await service.logoutCallCount() == 1)
        #expect(await service.lastLogoutRefreshToken() == "refresh-synthetic")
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

    @Test func concurrentRestoreRequestsShareOneRefreshAndPersistRotatedToken() async throws {
        let service = FakeMobileAuthService(refreshDelayNanoseconds: 80_000_000)
        let store = InMemoryRefreshTokenStore(token: "refresh-old-synthetic")
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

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
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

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
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

        do {
            _ = try await coordinator.restoreSession()
            Issue.record("Expected inactive restored profile rejection")
        } catch let error as AuthenticationError {
            #expect(error == .unauthorized)
        }

        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
        #expect(await service.logoutCallCount() == 1)
        #expect(await service.lastLogoutAccessToken() == "access-refreshed-synthetic")
        #expect(await service.lastLogoutRefreshToken() == "refresh-rotated-synthetic")
    }

    @Test func revokedRefreshClearsLocalSession() async throws {
        let service = FakeMobileAuthService(refreshError: HTTPClientError.http(statusCode: 401, error: nil))
        let store = InMemoryRefreshTokenStore(token: "refresh-revoked-synthetic")
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

        do {
            let restored = try await coordinator.restoreSession()
            #expect(restored == nil)
        } catch let error as AuthenticationError {
            #expect(error == .sessionExpired)
        }
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func logoutDuringRefreshPreventsLateRefreshFromRestoringSession() async throws {
        let service = FakeMobileAuthService(blockRefresh: true)
        let store = InMemoryRefreshTokenStore(token: "refresh-race-synthetic")
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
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
        #expect(await service.lastLogoutAccessToken() == "access-late-synthetic")
        #expect(await service.lastLogoutRefreshToken() == "refresh-late-synthetic")
    }

    @Test func loginResponseArrivingAfterLogoutIsRevokedCompensatorily() async throws {
        let service = FakeMobileAuthService(blockLogin: true)
        let store = InMemoryRefreshTokenStore()
        let coordinator = SessionCoordinator(service: service, tokenStore: store)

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
        #expect(await service.logoutCallCount() == 1)
        #expect(await service.lastLogoutAccessToken() == "access-synthetic")
        #expect(await service.lastLogoutRefreshToken() == "refresh-synthetic")
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func logoutRefreshesBeforeRevocationWithoutParsingOpaqueExpiry() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        try await coordinator.logout()

        #expect(await service.refreshCallCount() == 1)
        #expect(await service.lastLogoutAccessToken() == "access-refreshed-synthetic")
        #expect(await service.lastLogoutRefreshToken() == "refresh-rotated-synthetic")
        #expect(try store.read() == nil)
    }

    @Test func logoutAllIsExplicitlyNoContentAndDoesNotNeedRefreshBody() async throws {
        let service = FakeMobileAuthService()
        let store = InMemoryRefreshTokenStore()
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
        _ = try await coordinator.login(LoginCredentials(email: "student@example.edu", password: "synthetic-password"))

        try await coordinator.logoutAll()

        #expect(await service.logoutAllCallCount() == 1)
        #expect(try store.read() == nil)
        #expect(await coordinator.currentUser() == nil)
    }

    @Test func logoutAllFallsBackToInMemoryAccessTokenWhenRefreshFails() async throws {
        let service = FakeMobileAuthService(refreshError: HTTPClientError.timedOut)
        let store = InMemoryRefreshTokenStore()
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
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
        let coordinator = SessionCoordinator(service: service, tokenStore: store)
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
}

nonisolated final class InMemoryRefreshTokenStore: RefreshTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?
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
        token = nil
        let observer = onDelete
        lock.unlock()
        observer?()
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
    private var logoutCount = 0
    private var latestEmail: String?
    private var loginError: HTTPClientError?
    private var currentUserError: HTTPClientError?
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
    private var logoutTokens: (String, String)?
    private var logoutAllAccessToken: String?
    private var userResponse: AuthMeResponseDTO
    private var userStatus = "ACTIVE"

    init(
        loginError: HTTPClientError? = nil,
        refreshError: HTTPClientError? = nil,
        refreshDelayNanoseconds: UInt64 = 0,
        blockRefresh: Bool = false,
        blockLogin: Bool = false
    ) {
        self.loginError = loginError
        self.refreshError = refreshError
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
            expiresIn: "900s",
            sessionScope: .mobile
        )
    }

    func refresh(refreshToken: String) async throws -> RefreshResponseDTO {
        refreshCount += 1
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
            expiresIn: "900s",
            sessionId: "123e4567-e89b-12d3-a456-426614174000",
            sessionScope: .mobile
        )
    }

    func currentUser(accessToken: String) async throws -> AuthMeResponseDTO {
        if let currentUserError { throw currentUserError }
        guard let latestEmail else { return userResponse }
        return Self.userResponse(email: latestEmail, roles: userResponse.userRoles, status: userStatus)
    }

    func logout(accessToken: String, refreshToken: String) async throws {
        logoutCount += 1
        logoutTokens = (accessToken, refreshToken)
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
    func logoutCallCount() -> Int { logoutCount }
    func lastLoginEmail() -> String? { latestEmail }
    func lastLogoutAccessToken() -> String? { logoutTokens?.0 }
    func lastLogoutRefreshToken() -> String? { logoutTokens?.1 }
    func lastLogoutAllAccessToken() -> String? { logoutAllAccessToken }

    func setLoginError(_ error: HTTPClientError?) { loginError = error }
    func setCurrentUserError(_ error: HTTPClientError?) { currentUserError = error }
    func setCurrentUserStatus(_ status: String) { userStatus = status }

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
