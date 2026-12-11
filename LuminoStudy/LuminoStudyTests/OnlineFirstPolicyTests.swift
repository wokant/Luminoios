import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct OnlineFirstPolicyTests {
    @Test func startupDoesNotRestoreAnOfflineGrantWhenSessionValidationCannotReachBackend() async {
        let repository = ScriptedSessionRepository(results: [.failure(.networkUnavailable)])
        var authenticationChanges = 0
        let viewModel = LoginViewModel(repository: repository) { _ in authenticationChanges += 1 }

        await viewModel.restoreSession()

        #expect(viewModel.authenticatedUser == nil)
        #expect(viewModel.requiresInternetConnection)
        #expect(viewModel.statusMessage == nil)
        #expect(authenticationChanges == 0)
        #expect(await repository.restoreCalls == 1)
    }

    @Test func retryAfterConnectivityRestoresOnlineSession() async {
        let user = makeSnapshot()
        let repository = ScriptedSessionRepository(results: [
            .failure(.networkUnavailable),
            .success(user)
        ])
        var authenticatedUser: AuthenticatedUserSnapshot?
        let viewModel = LoginViewModel(repository: repository) { authenticatedUser = $0 }

        await viewModel.restoreSession()
        #expect(viewModel.requiresInternetConnection)

        await viewModel.retrySessionValidation()

        #expect(!viewModel.requiresInternetConnection)
        #expect(authenticatedUser == user)
        #expect(viewModel.authenticatedUser == user)
    }

    @Test func temporaryHTTPFailuresRequireOnlineSessionValidationButAuthorizationDenialsDoNot() async {
        for error in [AuthenticationError.rateLimited, .server(statusCode: 503), .server(statusCode: 429)] {
            let viewModel = LoginViewModel(repository: ScriptedSessionRepository(results: [.failure(error)]))
            await viewModel.restoreSession()
            #expect(viewModel.requiresInternetConnection)
            #expect(viewModel.statusMessage == nil)
        }

        for error in [AuthenticationError.unauthorized, .server(statusCode: 403)] {
            let viewModel = LoginViewModel(repository: ScriptedSessionRepository(results: [.failure(error)]))
            await viewModel.restoreSession()
            #expect(!viewModel.requiresInternetConnection)
            #expect(viewModel.statusMessage != nil)
        }
    }

    @Test func processLeaseExpiresMonotonicallyAndFailsClosedAcrossBoots() {
        let initial = TestLeaseClock(uptime: 100, bootSessionID: "boot-A")
        let lease = OfflineProcessLease(validatedAtUptime: 100, bootSessionID: "boot-A", validFor: 50)

        #expect(lease.isValid(using: initial))
        #expect(lease.remaining(using: initial) == 50)
        #expect(!lease.isValid(using: TestLeaseClock(uptime: 151, bootSessionID: "boot-A")))
        #expect(!lease.isValid(using: TestLeaseClock(uptime: 101, bootSessionID: "boot-B")))
        #expect(!lease.isValid(using: TestLeaseClock(uptime: 101, bootSessionID: nil)))
    }

    @Test func foregroundRequiresOnlineValidationBeforeMaintenanceWhenLeaseExpired() {
        let expiredLease = OfflineProcessLease(validatedAtUptime: 100, bootSessionID: "boot-A", validFor: 50)
        let expiredClock = TestLeaseClock(uptime: 151, bootSessionID: "boot-A")
        let validClock = TestLeaseClock(uptime: 149, bootSessionID: "boot-A")

        #expect(OfflinePersistenceRuntime.shouldCloseExpiredForegroundLease(
            hasActiveAuthorization: true,
            lease: expiredLease,
            using: expiredClock
        ))
        #expect(!OfflinePersistenceRuntime.shouldCloseExpiredForegroundLease(
            hasActiveAuthorization: true,
            lease: expiredLease,
            using: validClock
        ))
        #expect(!OfflinePersistenceRuntime.shouldCloseExpiredForegroundLease(
            hasActiveAuthorization: false,
            lease: nil,
            using: expiredClock
        ))
    }

    @Test func processLeaseNeverExceedsApprovedEightHours() {
        let lease = OfflineProcessLease(
            validatedAtUptime: 10,
            bootSessionID: "boot-A",
            validFor: OfflineProcessLease.maximumDuration * 2
        )

        #expect(lease.expiresAtUptime == 10 + 8 * 60 * 60)
    }

    @Test func verifiedGrantCanOnlyShortenTheActiveProcessLease() throws {
        let initialClock = TestLeaseClock(uptime: 100, bootSessionID: "boot-A")
        let original = OfflineProcessLease(validatedAtUptime: 100, bootSessionID: "boot-A", validFor: 1_000)
        let currentClock = TestLeaseClock(uptime: 400, bootSessionID: "boot-A")

        let shortGrantLease = try #require(original.restricted(to: 30, using: currentClock))
        #expect(shortGrantLease.expiresAtUptime == 430)
        #expect(shortGrantLease.isValid(using: TestLeaseClock(uptime: 429, bootSessionID: "boot-A")))
        #expect(!shortGrantLease.isValid(using: TestLeaseClock(uptime: 430, bootSessionID: "boot-A")))

        let longGrantLease = try #require(original.restricted(to: 5_000, using: currentClock))
        #expect(longGrantLease.expiresAtUptime == original.expiresAtUptime)
        #expect(longGrantLease.expiresAtUptime <= original.expiresAtUptime)
        #expect(initialClock.uptime < shortGrantLease.expiresAtUptime)
    }

    @Test func authorizedSnapshotAddsItsScopeOnlyAfterPersistenceInTheSameSession() throws {
        let hint = PortalContext(
            profileID: "11111111-1111-4111-8111-111111111111",
            schoolID: "22222222-2222-4222-8222-222222222222",
            role: .student
        )
        let dashboard = try makePolicyScope(module: .dashboard, filters: [:])
        let gradesFilters = [
            "academicYearId": "33333333-3333-4333-8333-333333333333",
            "academicPeriodId": "44444444-4444-4444-8444-444444444444"
        ]
        let grades = try makePolicyScope(module: .grades, filters: gradesFilters)
        var activeSessionScopes = [dashboard]

        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: activeSessionScopes,
            module: .grades,
            requestedFilters: [:],
            matching: hint
        ) == nil)

        let failedSaveRegistered = OfflinePersistenceRuntime.registerPersistedScope(
            grades,
            into: &activeSessionScopes,
            persistenceSucceeded: false,
            sameContext: true
        )
        #expect(!failedSaveRegistered)
        #expect(activeSessionScopes == [dashboard])

        let successfulSaveRegistered = OfflinePersistenceRuntime.registerPersistedScope(
            grades,
            into: &activeSessionScopes,
            persistenceSucceeded: true,
            sameContext: true
        )
        #expect(successfulSaveRegistered)
        #expect(OfflineGrantScopeSelection.uniqueFilters(
            from: activeSessionScopes,
            module: .grades,
            requestedFilters: [:],
            matching: hint
        ) == gradesFilters)

        #expect(OfflinePersistenceRuntime.registerPersistedScope(
            grades,
            into: &activeSessionScopes,
            persistenceSucceeded: true,
            sameContext: true
        ))
        #expect(activeSessionScopes.filter { $0 == grades }.count == 1)
    }
}

private actor ScriptedSessionRepository: AuthenticationRepository {
    private var results: [Result<AuthenticatedUserSnapshot?, AuthenticationError>]
    private(set) var restoreCalls = 0

    init(results: [Result<AuthenticatedUserSnapshot?, AuthenticationError>]) {
        self.results = results
    }

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        throw AuthenticationError.noActiveSession
    }

    func restoreSession() async throws -> AuthenticatedUserSnapshot? {
        restoreCalls += 1
        guard !results.isEmpty else { return nil }
        return try results.removeFirst().get()
    }

    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func logout() async throws {}
    func logoutAll() async throws {}
}

private struct TestLeaseClock: OfflineMonotonicClock {
    let uptime: TimeInterval
    let bootSessionID: String?
}

private func makeSnapshot() -> AuthenticatedUserSnapshot {
    let school = MobileSchool(id: "school-synthetic", name: "Synthetic School", isActive: true)
    return AuthenticatedUserSnapshot(
        profile: MobileUserProfile(
            id: "user-synthetic",
            email: "student@example.test",
            firstName: "Synthetic",
            lastName: "Student",
            phone: nil,
            status: "ACTIVE"
        ),
        memberships: [MobileMembership(schoolId: school.id, status: "ACTIVE", school: school)],
        roles: [MobileRoleAssignment(role: .student, schoolId: school.id)],
        expiresIn: "15m"
    )
}

private func makePolicyScope(
    module: OfflineAcademicModule,
    filters: [String: String]
) throws -> OfflineSnapshotScope {
    try OfflineSnapshotScope(
        userID: "11111111-1111-4111-8111-111111111111",
        sessionID: "55555555-5555-4555-8555-555555555555",
        deviceThumbprint: String(repeating: "A", count: 43),
        institutionID: "22222222-2222-4222-8222-222222222222",
        role: "STUDENT",
        studentID: "66666666-6666-4666-8666-666666666666",
        contextRevision: String(repeating: "B", count: 43),
        module: module,
        filters: filters
    )
}
