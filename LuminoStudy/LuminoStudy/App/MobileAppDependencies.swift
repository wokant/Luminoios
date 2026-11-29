import Foundation

enum MobileAppDependencies {
    static func makeAuthenticationRepository(
        configuration: APIConfiguration? = nil,
        tokenStore: any RefreshTokenStore = KeychainRefreshTokenStore(),
        session: URLSession? = nil
    ) throws -> any AuthenticationRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        let service = MobileAuthRemoteService(httpClient: httpClient)
        return SessionCoordinator(service: service, tokenStore: tokenStore)
    }
}
