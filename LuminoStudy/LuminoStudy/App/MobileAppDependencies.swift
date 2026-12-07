import Foundation

enum MobileAppDependencies {
    private static var pendingLogoutConnectivityMonitor: PendingMobileLogoutConnectivityMonitor?

    static func makeAuthenticationRepository(
        configuration: APIConfiguration? = nil,
        tokenStore: any RefreshTokenStore = KeychainRefreshTokenStore(),
        session: URLSession? = nil
    ) throws -> any AuthenticationRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        let service = MobileAuthRemoteService(httpClient: httpClient)
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: tokenStore,
            pendingLogoutStore: KeychainPendingMobileLogoutStore()
        )
        let monitor = PendingMobileLogoutConnectivityMonitor {
            Task { await coordinator.retryPendingMobileLogouts() }
            Task { @MainActor in await OfflinePersistenceRuntime.connectivityRestored() }
        }
        pendingLogoutConnectivityMonitor = monitor
        monitor.start()
        Task { await coordinator.retryPendingMobileLogouts() }
        return coordinator
    }

    static func makeStudentDashboardRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil
    ) throws -> any StudentDashboardRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        return StudentDashboardRemoteRepository(
            httpClient: httpClient,
            authenticationRepository: authenticationRepository
        )
    }
}
