import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct PortalContextTests {
    @Test func derivesSingleInstitutionAndRoleFromAuthorizedSnapshot() {
        let snapshot = SnapshotFactory.snapshot()
        let institutions = AuthorizedPortalContexts.institutions(in: snapshot)

        #expect(institutions.count == 1)
        #expect(institutions.first?.roles == [.teacher])
        #expect(AuthorizedPortalContexts.contains(
            PortalContext(profileID: "profile-1", schoolID: "school-1", role: .teacher),
            in: snapshot
        ))
    }

    @Test func filtersInactiveMismatchedAndAdministrativeAssignments() {
        let snapshot = SnapshotFactory.snapshot(
            memberships: [
                SnapshotFactory.membership("school-1", status: "ACTIVE", active: true),
                SnapshotFactory.membership("school-2", status: "SUSPENDED", active: true),
                SnapshotFactory.membership("school-3", status: "ACTIVE", active: false),
                SnapshotFactory.membership("school-4", status: "ACTIVE", active: true, schoolID: "different-id")
            ],
            roles: [
                MobileRoleAssignment(role: .student, schoolId: "school-1"),
                MobileRoleAssignment(role: .teacher, schoolId: "school-2"),
                MobileRoleAssignment(role: .guardian, schoolId: "school-3"),
                MobileRoleAssignment(role: .teacher, schoolId: "school-4")
            ]
        )

        #expect(AuthorizedPortalContexts.institutions(in: snapshot).map(\.id) == ["school-1"])
        #expect(!AuthorizedPortalContexts.contains(
            PortalContext(profileID: "profile-1", schoolID: "school-2", role: .teacher),
            in: snapshot
        ))
    }

    @Test func resolvesMultipleInstitutionsAndRolesWithoutInventingContext() async throws {
        let repository = ContextRepository(snapshot: SnapshotFactory.snapshot(
            memberships: [
                SnapshotFactory.membership("school-1", name: "North", active: true),
                SnapshotFactory.membership("school-2", name: "South", active: true)
            ],
            roles: [
                MobileRoleAssignment(role: .student, schoolId: "school-1"),
                MobileRoleAssignment(role: .teacher, schoolId: "school-1"),
                MobileRoleAssignment(role: .guardian, schoolId: "school-2")
            ]
        ))
        let router = makeRouter(repository: repository)
        router.completeStartup(with: await repository.currentSnapshot())

        #expect(router.route == .institutionSelection)
        #expect(router.activeContext == nil)
        #expect(router.availableInstitutions.count == 2)

        router.selectInstitution("school-1")
        try await waitForRoute(.roleSelection, router: router)
        #expect(await repository.revalidationCount() == 1)
        #expect(router.availableRoles == [.student, .teacher])

        router.selectRole(.teacher)
        try await waitForRoute(.portal, router: router)
        #expect(router.activeContext?.role == .teacher)
        #expect(await repository.revalidationCount() == 2)
    }

    @Test func savedContextRestoresOnlyWhenItMatchesFreshAuthorizedSnapshot() async throws {
        let repository = ContextRepository(snapshot: SnapshotFactory.snapshot())
        let preferences = makePreferences()
        preferences.save(PortalContext(profileID: "profile-1", schoolID: "school-1", role: .teacher))
        let router = AppRouter(authenticationRepository: repository, preferenceStore: preferences)

        router.completeStartup(with: await repository.currentSnapshot())

        #expect(router.route == .portal)
        #expect(router.activeContext?.role == .teacher)

        await repository.setSnapshot(SnapshotFactory.snapshot(roles: []))
        router.authenticationDidChange(await repository.currentSnapshot())
        #expect(router.route == .noAuthorizedContext)
        #expect(router.activeContext == nil)
        #expect(preferences.load(profileID: "profile-1") == nil)
    }

    @Test func portalSessionExpirationClearsContextAndReturnsToLogin() async throws {
        let repository = ContextRepository(snapshot: SnapshotFactory.snapshot())
        let preferences = makePreferences()
        preferences.save(PortalContext(profileID: "profile-1", schoolID: "school-1", role: .teacher))
        let router = AppRouter(authenticationRepository: repository, preferenceStore: preferences)
        router.completeStartup(with: await repository.currentSnapshot())
        let previousContextGeneration = router.contextGeneration

        router.sessionExpiredFromPortal()

        #expect(router.route == .login)
        #expect(router.snapshot == nil)
        #expect(router.activeContext == nil)
        #expect(router.contextGeneration != previousContextGeneration)
        #expect(preferences.load(profileID: "profile-1") == nil)
    }

    @Test func onlineRevalidationRestoresPortalAfterOfflineLeaseExpires() async throws {
        let repository = ContextRepository(snapshot: SnapshotFactory.snapshot())
        let router = makeRouter(repository: repository)
        router.completeStartup(with: await repository.currentSnapshot())
        let context = try #require(router.activeContext)

        router.offlineAuthorizationExpired()
        #expect(router.requiresOnlineRevalidation)
        #expect(router.activeContext == context)

        #expect(await router.revalidateOfflineSessionAfterConnectivity())
        #expect(router.route == .portal)
        #expect(!router.requiresOnlineRevalidation)
        #expect(router.activeContext == context)
        #expect(await repository.revalidationCount() == 1)
    }

    @Test func staleSavedProfileCannotRestoreAnotherAccountContext() async throws {
        let repository = ContextRepository(snapshot: SnapshotFactory.snapshot(profileID: "profile-2"))
        let preferences = makePreferences()
        preferences.save(PortalContext(profileID: "profile-1", schoolID: "school-1", role: .teacher))
        let router = AppRouter(authenticationRepository: repository, preferenceStore: preferences)

        router.completeStartup(with: await repository.currentSnapshot())

        #expect(router.route == .portal)
        #expect(router.activeContext?.profileID == "profile-2")
        #expect(router.activeContext?.schoolID == "school-1")
    }

    @Test func contextSwitchInvalidatesOldNavigationAndRevokedRoleFallsBack() async throws {
        let initial = SnapshotFactory.snapshot(
            memberships: [
                SnapshotFactory.membership("school-1", name: "North", active: true),
                SnapshotFactory.membership("school-2", name: "South", active: true)
            ],
            roles: [
                MobileRoleAssignment(role: .teacher, schoolId: "school-1"),
                MobileRoleAssignment(role: .student, schoolId: "school-2")
            ]
        )
        let repository = ContextRepository(snapshot: initial)
        let router = makeRouter(repository: repository)
        router.completeStartup(with: initial)
        let priorGeneration = router.contextGeneration

        router.showInstitutionSelection()
        #expect(router.activeContext == nil)
        #expect(router.contextGeneration != priorGeneration)

        let revoked = SnapshotFactory.snapshot(
            memberships: [SnapshotFactory.membership("school-2", name: "South", active: true)],
            roles: [MobileRoleAssignment(role: .student, schoolId: "school-2")]
        )
        await repository.setSnapshot(revoked)
        router.selectInstitution("school-1")
        try await waitForRoute(.portal, router: router)

        #expect(router.activeContext?.schoolID == "school-2")
        #expect(router.activeContext?.role == .student)
        #expect(router.availableInstitutions.map(\.id) == ["school-2"])
    }

    @Test func adminOnlySnapshotHasNoMobileContext() async throws {
        let snapshot = SnapshotFactory.snapshot(memberships: [
            SnapshotFactory.membership("school-1", active: true)
        ], roles: [])
        let repository = ContextRepository(snapshot: snapshot)
        let router = makeRouter(repository: repository)

        router.completeStartup(with: snapshot)

        #expect(router.route == .noAuthorizedContext)
        #expect(router.availableInstitutions.isEmpty)
        #expect(router.activeContext == nil)
    }

    @Test func revalidationFailureNeverActivatesSelectedContext() async throws {
        let snapshot = SnapshotFactory.snapshot(memberships: [
            SnapshotFactory.membership("school-1", active: true),
            SnapshotFactory.membership("school-2", active: true)
        ], roles: [
            MobileRoleAssignment(role: .teacher, schoolId: "school-1"),
            MobileRoleAssignment(role: .student, schoolId: "school-2")
        ])
        let repository = ContextRepository(snapshot: snapshot)
        let router = makeRouter(repository: repository)
        router.completeStartup(with: snapshot)
        await repository.setRevalidationError(.networkUnavailable)

        router.selectInstitution("school-2")
        try await waitForRoute(.contextError, router: router)

        #expect(router.activeContext == nil)
    }

    @Test func expiredSessionReturnsToLoginAndRevokedContextShowsNoAccessState() async throws {
        let snapshot = SnapshotFactory.snapshot(memberships: [
            SnapshotFactory.membership("school-1", active: true),
            SnapshotFactory.membership("school-2", active: true)
        ], roles: [
            MobileRoleAssignment(role: .teacher, schoolId: "school-1"),
            MobileRoleAssignment(role: .student, schoolId: "school-2")
        ])
        let repository = ContextRepository(snapshot: snapshot)
        let expiredRouter = makeRouter(repository: repository)
        expiredRouter.completeStartup(with: snapshot)
        await repository.setRevalidationError(.sessionExpired)
        expiredRouter.selectInstitution("school-2")
        try await waitForRoute(.login, router: expiredRouter)
        #expect(expiredRouter.activeContext == nil)

        await repository.setRevalidationError(.contextNotAuthorized)
        let revokedRouter = makeRouter(repository: repository)
        revokedRouter.completeStartup(with: snapshot)
        revokedRouter.selectInstitution("school-2")
        try await waitForRoute(.noAuthorizedContext, router: revokedRouter)
        #expect(revokedRouter.activeContext == nil)
    }

    @Test func changingContextCancelsStaleSelectionResponse() async throws {
        let snapshot = SnapshotFactory.snapshot(memberships: [
            SnapshotFactory.membership("school-1", active: true),
            SnapshotFactory.membership("school-2", active: true)
        ], roles: [
            MobileRoleAssignment(role: .teacher, schoolId: "school-1"),
            MobileRoleAssignment(role: .student, schoolId: "school-2")
        ])
        let repository = ContextRepository(snapshot: snapshot)
        await repository.setRevalidationDelay(50_000_000)
        let router = makeRouter(repository: repository)
        router.completeStartup(with: snapshot)

        router.selectInstitution("school-2")
        try await Task.sleep(for: .milliseconds(5))
        router.showInstitutionSelection()
        try await Task.sleep(for: .milliseconds(80))

        #expect(router.route == .institutionSelection)
        #expect(router.activeContext == nil)
        #expect(await repository.revalidationCount() == 1)
    }

    @Test func quickInstitutionChangeDiscardsLateResponseFromPreviousContext() async throws {
        let initial = SnapshotFactory.snapshot(memberships: [
            SnapshotFactory.membership("school-1", name: "North", active: true),
            SnapshotFactory.membership("school-2", name: "South", active: true)
        ], roles: [
            MobileRoleAssignment(role: .teacher, schoolId: "school-1"),
            MobileRoleAssignment(role: .student, schoolId: "school-2")
        ])
        let repository = ContextRepository(snapshot: initial)
        await repository.suspendRevalidations()
        let router = makeRouter(repository: repository)
        router.completeStartup(with: initial)

        router.selectInstitution("school-1")
        try await waitForRevalidationCount(1, repository: repository)
        router.selectInstitution("school-2")
        try await waitForRevalidationCount(2, repository: repository)

        await repository.resumeRevalidation(at: 1)
        try await waitForRoute(.portal, router: router)
        #expect(router.activeContext?.schoolID == "school-2")
        #expect(router.activeContext?.role == .student)

        await repository.resumeRevalidation(at: 0)
        try await Task.sleep(for: .milliseconds(20))
        #expect(router.route == .portal)
        #expect(router.activeContext?.schoolID == "school-2")
        #expect(router.activeContext?.role == .student)
    }

    @Test func logoutDoesNotHideActiveSessionBeforeRepositoryResult() async throws {
        let snapshot = SnapshotFactory.snapshot()
        let repository = ContextRepository(snapshot: snapshot)
        let preferences = makePreferences()
        let router = AppRouter(authenticationRepository: repository, preferenceStore: preferences)
        router.completeStartup(with: snapshot)
        let savedContext = preferences.load(profileID: "profile-1")

        router.logout()
        #expect(router.route == .closingSession)
        #expect(router.activeContext != nil)
        #expect(preferences.load(profileID: "profile-1") == savedContext)

        router.onLogoutRequested = { [weak router] in
            router?.authenticationDidChange(snapshot)
        }
        router.logout()
        #expect(router.route == .portal)
        #expect(router.activeContext != nil)
    }

    @Test func logoutAndLogoutAllBlockOfflineAccessBeforeRouteTransition() async throws {
        let snapshot = SnapshotFactory.snapshot()
        let logoutRouter = makeRouter(repository: ContextRepository(snapshot: snapshot))
        logoutRouter.completeStartup(with: snapshot)
        var logoutEvents: [String] = []
        logoutRouter.onOfflineContextInvalidated = { logoutEvents.append("gate-closed-\(logoutRouter.route)") }
        logoutRouter.onLogoutRequested = { logoutEvents.append("request-\(logoutRouter.route)") }

        logoutRouter.logout()

        #expect(logoutEvents == ["gate-closed-portal", "request-closingSession"])
        #expect(logoutRouter.route == .closingSession)

        let logoutAllRouter = makeRouter(repository: ContextRepository(snapshot: snapshot))
        logoutAllRouter.completeStartup(with: snapshot)
        var logoutAllEvents: [String] = []
        logoutAllRouter.onOfflineContextInvalidated = { logoutAllEvents.append("gate-closed-\(logoutAllRouter.route)") }
        logoutAllRouter.onLogoutAllRequested = { logoutAllEvents.append("request-\(logoutAllRouter.route)") }

        logoutAllRouter.logoutAll()

        #expect(logoutAllEvents == ["gate-closed-portal", "request-closingSession"])
        #expect(logoutAllRouter.route == .closingSession)
    }

    @Test func failedSessionEndingKeepsPortalAndOffersSameActionRetry() async throws {
        let snapshot = SnapshotFactory.snapshot()
        let router = makeRouter(repository: ContextRepository(snapshot: snapshot))
        router.completeStartup(with: snapshot)
        router.sessionEndingFailed(message: "La sesión sigue activa; reintenta.", action: .logoutAll)

        #expect(router.route == .portal)
        #expect(router.activeContext != nil)
        #expect(router.logoutFailureMessage == "La sesión sigue activa; reintenta.")
        #expect(router.logoutFailureAction == .logoutAll)

        router.onLogoutAllRequested = { }
        router.retryFailedSessionEnding()

        #expect(router.route == .closingSession)
        #expect(router.logoutFailureMessage == nil)
        #expect(router.logoutFailureAction == nil)
    }

    private func makeRouter(repository: ContextRepository) -> AppRouter {
        AppRouter(authenticationRepository: repository, preferenceStore: makePreferences())
    }

    private func makePreferences() -> UserDefaultsPortalContextPreferenceStore {
        let defaults = UserDefaults(suiteName: "PortalContextTests-\(UUID().uuidString)")!
        return UserDefaultsPortalContextPreferenceStore(defaults: defaults)
    }

    private func waitForRoute(_ route: AppRoute, router: AppRouter) async throws {
        for _ in 0..<100 {
            if router.route == route { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Router did not reach expected route: \(route)")
    }

    private func waitForRevalidationCount(_ count: Int, repository: ContextRepository) async throws {
        for _ in 0..<100 {
            if await repository.revalidationCount() == count { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Repository did not start expected revalidation: \(count)")
    }
}

private actor ContextRepository: AuthenticationRepository {
    private var snapshot: AuthenticatedUserSnapshot
    private var failure: AuthenticationError?
    private var validationCount = 0
    private var revalidationDelay: UInt64 = 0
    private var suspendsRevalidations = false
    private var pendingRevalidations: [(
        CheckedContinuation<AuthenticatedUserSnapshot, Error>,
        AuthenticatedUserSnapshot
    )] = []

    init(snapshot: AuthenticatedUserSnapshot) {
        self.snapshot = snapshot
    }

    func currentSnapshot() -> AuthenticatedUserSnapshot { snapshot }
    func setSnapshot(_ snapshot: AuthenticatedUserSnapshot) { self.snapshot = snapshot }
    func setRevalidationError(_ error: AuthenticationError?) { failure = error }
    func setRevalidationDelay(_ nanoseconds: UInt64) { revalidationDelay = nanoseconds }
    func suspendRevalidations() { suspendsRevalidations = true }
    func resumeRevalidation(at index: Int) {
        let (continuation, response) = pendingRevalidations.remove(at: index)
        continuation.resume(returning: response)
    }
    func revalidationCount() -> Int { validationCount }

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { snapshot }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { snapshot }
    func currentUser() async -> AuthenticatedUserSnapshot? { snapshot }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot {
        validationCount += 1
        let response = snapshot
        if suspendsRevalidations {
            return try await withCheckedThrowingContinuation { continuation in
                pendingRevalidations.append((continuation, response))
            }
        }
        if revalidationDelay > 0 {
            try? await Task.sleep(for: .nanoseconds(Int64(revalidationDelay)))
        }
        if let failure { throw failure }
        return response
    }
    func validAccessToken() async throws -> String { "synthetic-access-token" }
    func logout() async throws { }
    func logoutAll() async throws { }
}

private enum SnapshotFactory {
    static func snapshot(
        profileID: String = "profile-1",
        memberships: [MobileMembership]? = nil,
        roles: [MobileRoleAssignment]? = nil
    ) -> AuthenticatedUserSnapshot {
        AuthenticatedUserSnapshot(
            profile: MobileUserProfile(
                id: profileID,
                email: "synthetic@example.test",
                firstName: "Synthetic",
                lastName: "User",
                phone: nil,
                status: "ACTIVE"
            ),
            memberships: memberships ?? [membership("school-1", active: true)],
            roles: roles ?? [MobileRoleAssignment(role: .teacher, schoolId: "school-1")],
            expiresIn: "synthetic"
        )
    }

    static func membership(
        _ id: String,
        name: String? = nil,
        status: String = "ACTIVE",
        active: Bool,
        schoolID: String? = nil
    ) -> MobileMembership {
        MobileMembership(
            schoolId: id,
            status: status,
            school: MobileSchool(id: schoolID ?? id, name: name ?? id, isActive: active)
        )
    }
}
