import Foundation

enum MobileAppDependencies {
    private static var pendingLogoutConnectivityMonitor: PendingMobileLogoutConnectivityMonitor?

    static func makeAuthenticationRepository(
        configuration: APIConfiguration? = nil,
        tokenStore: any RefreshTokenStore = KeychainRefreshTokenStore(),
        pendingLogoutStore: any PendingMobileLogoutStore = KeychainPendingMobileLogoutStore(),
        session: URLSession? = nil
    ) throws -> any AuthenticationRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        let service = MobileAuthRemoteService(httpClient: httpClient)
        let coordinator = SessionCoordinator(
            service: service,
            tokenStore: tokenStore,
            pendingLogoutStore: pendingLogoutStore
        )
        let monitor = PendingMobileLogoutConnectivityMonitor {
            Task { await coordinator.retryPendingMobileLogouts() }
            Task { @MainActor in
                await OfflinePersistenceRuntime.connectivityRestored()
                NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
            }
        }
        pendingLogoutConnectivityMonitor = monitor
        monitor.start()
        Task { await coordinator.retryPendingMobileLogouts() }
        return coordinator
    }

    static func makeStudentDashboardRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil,
        offlineGrantSource: any OfflineGrantReceiptSource = NoOfflineGrantReceiptSource()
    ) throws -> any StudentDashboardRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        return StudentDashboardRemoteRepository(
            httpClient: httpClient,
            authenticationRepository: authenticationRepository,
            offlineGrantSource: offlineGrantSource
        )
    }

    static func makeTeacherAttendanceRepository(authenticationRepository: any AuthenticationRepository) throws -> any TeacherAttendanceRepository {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: TeacherWriteRedirectGuard.shared, delegateQueue: nil)
        return TeacherAttendanceRemoteRepository(httpClient: URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: session),
                                                 authenticationRepository: authenticationRepository)
    }

    static func makeStudentTasksRepository(authenticationRepository: any AuthenticationRepository) throws -> any StudentTasksRepository {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: TeacherWriteRedirectGuard.shared, delegateQueue: nil)
        let client = URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: session)
        return StudentTasksRemoteRepository(httpClient: client, authenticationRepository: authenticationRepository)
    }

    static func makeTeacherTasksRepository(authenticationRepository: any AuthenticationRepository) throws -> any TeacherTasksRepository {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: TeacherWriteRedirectGuard.shared, delegateQueue: nil)
        let client = URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: session)
        return TeacherTasksRemoteRepository(httpClient: client, authenticationRepository: authenticationRepository)
    }

    static func makeTeacherGradesRepository(authenticationRepository: any AuthenticationRepository) throws -> any TeacherGradesRepository {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: TeacherWriteRedirectGuard.shared, delegateQueue: nil)
        let client = URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: session)
        return TeacherGradesRemoteRepository(httpClient: client, authenticationRepository: authenticationRepository)
    }

    static func makeTeacherStudentsScheduleRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil
    ) throws -> any TeacherStudentsScheduleRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let teacherSession: URLSession
        if let session {
            teacherSession = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            teacherSession = URLSession(configuration: configuration)
        }
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: teacherSession)
        return TeacherStudentsScheduleRemoteRepository(httpClient: httpClient, authenticationRepository: authenticationRepository)
    }

    static func makeTeacherContextRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil
    ) throws -> any TeacherContextRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        // Teacher responses must never be written to the shared HTTP cache.
        let teacherSession: URLSession
        if let session {
            teacherSession = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            teacherSession = URLSession(configuration: configuration)
        }
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: teacherSession)
        return TeacherContextRemoteRepository(httpClient: httpClient, authenticationRepository: authenticationRepository)
    }

    static func makeGuardianContextRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil
    ) throws -> any GuardianContextRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        return GuardianContextRemoteRepository(httpClient: httpClient, authenticationRepository: authenticationRepository)
    }

    static func makeGuardianDashboardRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil
    ) throws -> any GuardianDashboardRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        return GuardianDashboardRemoteRepository(httpClient: httpClient, authenticationRepository: authenticationRepository)
    }

    static func makeMessagingSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: FinanceRedirectGuard.shared, delegateQueue: nil)
    }

    static func makeMessagingRepository(authenticationRepository: any AuthenticationRepository) throws -> any MessagingRepository {
        let session = makeMessagingSession()
        let http = URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: session)
        return RemoteMessagingRepository(http: http, auth: authenticationRepository)
    }

    static func makeGuardianFinanceRepository(authenticationRepository: any AuthenticationRepository) throws -> any GuardianFinanceRepository {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: FinanceRedirectGuard.shared, delegateQueue: nil)
        let http = URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: session)
        return RemoteGuardianFinanceRepository(http: http, auth: authenticationRepository)
    }

    static func makePublishedReportsRepository(authenticationRepository: any AuthenticationRepository) throws -> any PublishedReportsRepository {
        let http = URLSessionHTTPClient(configuration: try APIConfiguration.load(), session: nil)
        return RemotePublishedReportsRepository(http: http, auth: authenticationRepository)
    }

    static func makeGuardianAcademicRepository(
        authenticationRepository: any AuthenticationRepository,
        configuration: APIConfiguration? = nil,
        session: URLSession? = nil
    ) throws -> any GuardianSubjectsRepository & GuardianSubjectDetailRepository & GuardianScheduleRepository & GuardianProgressRepository & GuardianContentRepository & GuardianNotificationsRepository {
        let resolvedConfiguration = try configuration ?? APIConfiguration.load()
        let httpClient = URLSessionHTTPClient(configuration: resolvedConfiguration, session: session)
        return GuardianAcademicRemoteRepository(httpClient: httpClient, authenticationRepository: authenticationRepository)
    }
}
