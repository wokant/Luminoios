import Testing
@testable import LuminoStudy

private actor FeatureTestAuthentication: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func logout() async throws {}
    func logoutAll() async throws {}
}

@MainActor
struct MobileFeatureRepositoriesTests {
    @Test func retainedFeaturesUseTheOriginalAuthenticationCoordinator() throws {
        let original = FeatureTestAuthentication()
        let retained = MobileFeatureRepositories(authenticationRepository: original)
        let recreated = MobileFeatureRepositories(authenticationRepository: FeatureTestAuthentication())

        let finance = try #require(retained.finance as? RemoteGuardianFinanceRepository)
        let reports = try #require(retained.reports as? RemotePublishedReportsRepository)
        let messages = try #require(retained.messaging as? RemoteMessagingRepository)
        #expect(finance.auth as AnyObject === original)
        #expect(reports.auth as AnyObject === original)
        #expect(messages.auth as AnyObject === original)
        let other = try #require(recreated.finance as? RemoteGuardianFinanceRepository)
        #expect(other.auth as AnyObject !== original)
    }
}
