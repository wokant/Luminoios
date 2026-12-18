import SwiftUI
import Combine

struct ContentView: View {
    @StateObject private var featureRepositories: MobileFeatureRepositories
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var router: AppRouter
    @StateObject private var loginViewModel: LoginViewModel
    @StateObject private var studentAcademicViewModels: StudentAcademicViewModels
    @StateObject private var teacherAttendanceViewModel: TeacherAttendanceViewModel
    @StateObject private var teacherTasksViewModel: TeacherTasksViewModel
    @StateObject private var teacherGradesViewModel: TeacherGradesViewModel
    @StateObject private var teacherStudentsScheduleViewModel: TeacherStudentsScheduleViewModel
    @StateObject private var teacherContextSelectionViewModel: TeacherContextSelectionViewModel
    @StateObject private var guardianContextSelectionViewModel: GuardianContextSelectionViewModel
    @StateObject private var guardianDashboardViewModel: GuardianDashboardViewModel
    @StateObject private var guardianSubjectsViewModel: GuardianSubjectsViewModel
    @StateObject private var guardianSubjectDetailViewModel: GuardianSubjectDetailViewModel
    @StateObject private var guardianScheduleViewModel: GuardianScheduleViewModel
    @StateObject private var guardianGradesViewModel: GuardianProgressViewModel
    @StateObject private var guardianAttendanceViewModel: GuardianProgressViewModel
    @StateObject private var guardianProgressViewModel: GuardianProgressViewModel
    @StateObject private var guardianTasksViewModel: GuardianTasksViewModel
    @StateObject private var guardianNewsViewModel: GuardianNewsViewModel
    @StateObject private var guardianEventsViewModel: GuardianEventsViewModel
    @StateObject private var guardianNotificationsViewModel: GuardianNotificationsViewModel

    private var selectedLanguage: AppLanguage {
        AppLanguage.detect(preferredLanguages: Locale.preferredLanguages)
    }

    init(authenticationRepository override: (any AuthenticationRepository)? = nil) {
        let repository: any AuthenticationRepository
        let contextPreferenceStore: any PortalContextPreferenceStore
        if let override {
            repository = override
            contextPreferenceStore = UserDefaultsPortalContextPreferenceStore()
        } else {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant"),
               let suiteName = ProcessInfo.processInfo.environment["LUMINO_UI_TEST_CONTEXT_SUITE"],
               let defaults = UserDefaults(suiteName: suiteName) {
                repository = Self.makeDefaultRepository(offlineTestNamespace: Self.offlineTestNamespace(from: suiteName))
                contextPreferenceStore = UserDefaultsPortalContextPreferenceStore(defaults: defaults)
            } else if ProcessInfo.processInfo.arguments.contains("--ui-test-auth-fixture") {
                repository = UITestAuthenticationRepository()
                let suiteName = "com.wokant.LuminoStudy.uitest.\(UUID().uuidString)"
                contextPreferenceStore = UserDefaultsPortalContextPreferenceStore(
                    defaults: UserDefaults(suiteName: suiteName)!
                )
            } else {
                repository = Self.makeDefaultRepository()
                contextPreferenceStore = UserDefaultsPortalContextPreferenceStore()
            }
            #else
            repository = Self.makeDefaultRepository()
            contextPreferenceStore = UserDefaultsPortalContextPreferenceStore()
            #endif
        }

        _featureRepositories = StateObject(wrappedValue: MobileFeatureRepositories(authenticationRepository: repository))
        let appRouter = AppRouter(
            authenticationRepository: repository,
            preferenceStore: contextPreferenceStore
        )
        let login = LoginViewModel(
            repository: repository,
            onAuthenticationChange: { [weak appRouter] snapshot in
                appRouter?.authenticationDidChange(snapshot)
            }
        )
        appRouter.onOfflineContextInvalidated = {
            OfflinePersistenceRuntime.blockAndInvalidateAll()
        }
        appRouter.onOfflineContextValidated = { context in
            _ = await OfflinePersistenceRuntime.authorizeAfterBackendValidation(matching: context)
        }
        appRouter.onLogoutRequested = { [weak login, weak appRouter] in
            Task { @MainActor in
                let offlineInvalidated = await OfflinePersistenceRuntime.invalidateAll()
                await login?.logout()
                if !offlineInvalidated { appRouter?.offlinePersistenceInvalidationFailed() }
                guard let login, login.statusIsError else {
                    return
                }
                appRouter?.sessionEndingFailed(
                    message: "No se pudo guardar la revocación segura. Tu sesión sigue activa; reintenta el cierre.",
                    action: .logout
                )
            }
        }
        appRouter.onLogoutAllRequested = { [weak login, weak appRouter] in
            Task { @MainActor in
                let offlineInvalidated = await OfflinePersistenceRuntime.invalidateAll()
                await login?.logoutAll()
                if !offlineInvalidated { appRouter?.offlinePersistenceInvalidationFailed() }
                guard let login, login.statusIsError else {
                    return
                }
                appRouter?.sessionEndingFailed(
                    message: "No se pudo cerrar todas las sesiones. Tu sesión actual sigue activa; reintenta.",
                    action: .logoutAll
                )
            }
        }
        appRouter.onSessionExpired = { [weak login] in
            login?.resetAfterSessionExpiration()
            OfflinePersistenceRuntime.blockAndInvalidateAll()
        }
        let dashboardRepository: any StudentDashboardRepository
        #if DEBUG
        let offlineGrantSource: any OfflineGrantReceiptSource =
            ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant")
                ? Self.makeUITestOfflineGrantReceiptSource()
                : NoOfflineGrantReceiptSource()
        #else
        let offlineGrantSource: any OfflineGrantReceiptSource = NoOfflineGrantReceiptSource()
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-dashboard-fixture") {
            dashboardRepository = UITestStudentDashboardRepository()
        } else {
            dashboardRepository = (try? MobileAppDependencies.makeStudentDashboardRepository(
                authenticationRepository: repository,
                offlineGrantSource: offlineGrantSource
            )) ?? UnconfiguredStudentDashboardRepository()
        }
        #else
        dashboardRepository = (try? MobileAppDependencies.makeStudentDashboardRepository(
            authenticationRepository: repository,
            offlineGrantSource: offlineGrantSource
        )) ?? UnconfiguredStudentDashboardRepository()
        #endif
        _router = StateObject(wrappedValue: appRouter)
        _loginViewModel = StateObject(wrappedValue: login)
        _studentAcademicViewModels = StateObject(
            wrappedValue: StudentAcademicViewModels(repository: dashboardRepository, tasksRepository: (try? MobileAppDependencies.makeStudentTasksRepository(authenticationRepository: repository)) ?? UnconfiguredStudentTasksRepository())
        )
        let teacherAttendanceRepository = (try? MobileAppDependencies.makeTeacherAttendanceRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredTeacherAttendanceRepository()
        _teacherAttendanceViewModel = StateObject(wrappedValue: TeacherAttendanceViewModel(repository: teacherAttendanceRepository))
        let teacherTasksRepository = (try? MobileAppDependencies.makeTeacherTasksRepository(authenticationRepository: repository)) ?? UnconfiguredTeacherTasksRepository()
        _teacherTasksViewModel = StateObject(wrappedValue: TeacherTasksViewModel(repository: teacherTasksRepository))
        let teacherGradesRepository = (try? MobileAppDependencies.makeTeacherGradesRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredTeacherGradesRepository()
        _teacherGradesViewModel = StateObject(wrappedValue: TeacherGradesViewModel(repository: teacherGradesRepository))
        let teacherAcademicRepository = (try? MobileAppDependencies.makeTeacherStudentsScheduleRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredTeacherStudentsScheduleRepository()
        _teacherStudentsScheduleViewModel = StateObject(
            wrappedValue: TeacherStudentsScheduleViewModel(repository: teacherAcademicRepository)
        )
        let teacherRepository: any TeacherContextRepository
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-auth-fixture") {
            teacherRepository = UITestTeacherContextRepository()
        } else {
            teacherRepository = (try? MobileAppDependencies.makeTeacherContextRepository(
                authenticationRepository: repository
            )) ?? UnconfiguredTeacherContextRepository()
        }
        #else
        teacherRepository = (try? MobileAppDependencies.makeTeacherContextRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredTeacherContextRepository()
        #endif
        _teacherContextSelectionViewModel = StateObject(
            wrappedValue: TeacherContextSelectionViewModel(repository: teacherRepository)
        )
        let guardianRepository = (try? MobileAppDependencies.makeGuardianContextRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredGuardianContextRepository()
        _guardianContextSelectionViewModel = StateObject(
            wrappedValue: GuardianContextSelectionViewModel(repository: guardianRepository)
        )
        let guardianDashboardRepository = (try? MobileAppDependencies.makeGuardianDashboardRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredGuardianDashboardRepository()
        _guardianDashboardViewModel = StateObject(
            wrappedValue: GuardianDashboardViewModel(repository: guardianDashboardRepository)
        )
        let guardianAcademicRepository = (try? MobileAppDependencies.makeGuardianAcademicRepository(
            authenticationRepository: repository
        )) ?? UnconfiguredGuardianAcademicRepository()
        _guardianSubjectsViewModel = StateObject(
            wrappedValue: GuardianSubjectsViewModel(repository: guardianAcademicRepository)
        )
        _guardianSubjectDetailViewModel = StateObject(
            wrappedValue: GuardianSubjectDetailViewModel(repository: guardianAcademicRepository)
        )
        _guardianGradesViewModel = StateObject(wrappedValue: GuardianGradesViewModel(repository: guardianAcademicRepository))
        _guardianAttendanceViewModel = StateObject(wrappedValue: GuardianAttendanceViewModel(repository: guardianAcademicRepository))
        _guardianProgressViewModel = StateObject(wrappedValue: GuardianOverviewViewModel(repository: guardianAcademicRepository))
        _guardianTasksViewModel = StateObject(wrappedValue: GuardianTasksViewModel(repository: guardianAcademicRepository))
        _guardianNewsViewModel = StateObject(wrappedValue: GuardianNewsViewModel(repository: guardianAcademicRepository))
        _guardianEventsViewModel = StateObject(wrappedValue: GuardianEventsViewModel(repository: guardianAcademicRepository))
        _guardianNotificationsViewModel = StateObject(wrappedValue: GuardianNotificationsViewModel(repository: guardianAcademicRepository))
        _guardianScheduleViewModel = StateObject(
            wrappedValue: GuardianScheduleViewModel(repository: guardianAcademicRepository)
        )
    }

    var body: some View {
        Group {
            switch router.route {
            case .splash:
                SplashView()
                    .task {
                        guard !ProcessInfo.processInfo.arguments.contains("--lumino-hold-splash") else { return }
                        try? await Task.sleep(for: .milliseconds(850))
                        await loginViewModel.restoreSession()
                        if router.route == .splash {
                            router.showLogin()
                        }
                    }
            case .login:
                LoginView(viewModel: loginViewModel)
            case .verifyingContext:
                verifyingContextView
            case .institutionSelection:
                NavigationStack {
                    InstitutionSelectionView(router: router)
                }
            case .roleSelection:
                NavigationStack {
                    RoleSelectionView(router: router)
                }
            case .noAuthorizedContext:
                NavigationStack {
                    NoAuthorizedContextView(router: router)
                }
            case .contextError:
                NavigationStack {
                    ContextErrorView(router: router)
                }
            case .closingSession:
                closingSessionView
            case .portal:
                if router.activeContext?.role == .guardian {
                    NavigationStack {
                        GuardianChildSelectionView(
                            router: router,
                            viewModel: guardianContextSelectionViewModel,
                            dashboardViewModel: guardianDashboardViewModel,
                            subjectsViewModel: guardianSubjectsViewModel,
                            subjectDetailViewModel: guardianSubjectDetailViewModel,
                            scheduleViewModel: guardianScheduleViewModel,
                            gradesViewModel: guardianGradesViewModel,
                            attendanceViewModel: guardianAttendanceViewModel,
                            progressViewModel: guardianProgressViewModel,
                            tasksViewModel: guardianTasksViewModel,
                            newsViewModel: guardianNewsViewModel,
                            eventsViewModel: guardianEventsViewModel,
                            notificationsViewModel: guardianNotificationsViewModel
                        )
                    }
                } else if router.activeContext?.role == .teacher {
                    NavigationStack {
                        TeacherContextSelectionView(router: router, viewModel: teacherContextSelectionViewModel, attendanceViewModel: teacherAttendanceViewModel, tasksViewModel: teacherTasksViewModel, gradesViewModel: teacherGradesViewModel, academicViewModel: teacherStudentsScheduleViewModel)
                    }
                } else {
                    PortalShellView(router: router, studentAcademicViewModels: studentAcademicViewModels)
                }
            }
        }
        .environment(\.messagingRepository, featureRepositories.messaging)
        .environment(\.guardianFinanceRepository, featureRepositories.finance)
        .environment(\.publishedReportsRepository, featureRepositories.reports)
        .environment(\.locale, selectedLanguage.locale)
        .tint(LuminoColors.academicInteraction)
        .animation(.easeInOut(duration: 0.2), value: router.route)
        .onChange(of: router.contextGeneration) {
            studentAcademicViewModels.clear()
            teacherContextSelectionViewModel.clear()
            teacherStudentsScheduleViewModel.clear()
            teacherGradesViewModel.clear()
            teacherTasksViewModel.clear()
            teacherAttendanceViewModel.clear()
            guardianContextSelectionViewModel.clear()
            guardianDashboardViewModel.clear()
            guardianSubjectsViewModel.clear()
            guardianSubjectDetailViewModel.clear()
            guardianScheduleViewModel.clear()
            guardianGradesViewModel.clear()
            guardianAttendanceViewModel.clear()
            guardianProgressViewModel.clear()
            guardianTasksViewModel.clear()
            guardianNewsViewModel.clear()
            guardianEventsViewModel.clear()
            guardianNotificationsViewModel.clear()
        }
    }

    private var verifyingContextView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(LuminoColors.loadingIndicator(for: colorScheme))
                .accessibilityLabel("Verificando institución y perfil")
            Text("Verificando tu contexto")
                .font(.headline)
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityIdentifier("verifyingContextScreen")
    }

    private var closingSessionView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(LuminoColors.loadingIndicator(for: colorScheme))
                .accessibilityLabel("Cerrando sesión")
            Text("Cerrando sesión de forma segura")
                .font(.headline)
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityIdentifier("closingSessionScreen")
    }

    private static func makeDefaultRepository(offlineTestNamespace: String? = nil) -> any AuthenticationRepository {
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant") {
                guard let offlineTestNamespace else { return UnconfiguredAuthenticationRepository() }
                return try MobileAppDependencies.makeAuthenticationRepository(
                    tokenStore: KeychainRefreshTokenStore(
                        service: "com.wokant.LuminoStudy.uitest.\(offlineTestNamespace).session"
                    ),
                    pendingLogoutStore: KeychainPendingMobileLogoutStore(
                        service: "com.wokant.LuminoStudy.uitest.\(offlineTestNamespace).pending-logout"
                    )
                )
            }
            #endif
            return try MobileAppDependencies.makeAuthenticationRepository()
        } catch {
            return UnconfiguredAuthenticationRepository()
        }
    }

    #if DEBUG
    private static func offlineTestNamespace(from suiteName: String) -> String? {
        let prefix = "com.wokant.LuminoStudy.uitest.offline-context."
        guard suiteName.hasPrefix(prefix) else { return nil }
        let suffix = String(suiteName.dropFirst(prefix.count))
        guard let uuid = UUID(uuidString: suffix) else { return nil }
        return uuid.uuidString.lowercased()
    }

    private static func makeUITestOfflineGrantReceiptSource() -> any OfflineGrantReceiptSource {
        guard let suiteName = ProcessInfo.processInfo.environment["LUMINO_UI_TEST_CONTEXT_SUITE"],
              let testID = offlineTestNamespace(from: suiteName) else {
            return NoOfflineGrantReceiptSource()
        }
        let namespace = "uitest-\(testID)"
        return UITestOfflineGrantReceiptSource(
            contextSuiteName: suiteName,
            keyVault: KeychainOfflineKeyVault(
                bundleIdentifier: "com.wokant.LuminoStudy.\(namespace)"
            )
        )
    }
    #endif
}

private struct UnconfiguredGuardianAcademicRepository: GuardianSubjectsRepository, GuardianSubjectDetailRepository, GuardianScheduleRepository, GuardianProgressRepository, GuardianContentRepository, GuardianNotificationsRepository {
    func notifications(schoolID: String, cursor: String?) async throws -> GuardianNotificationPage { throw HTTPClientError.invalidResponse }
    func unreadCount(schoolID: String) async throws -> Int { throw HTTPClientError.invalidResponse }
    func markRead(schoolID: String, id: String) async throws -> GuardianNotification { throw HTTPClientError.invalidResponse }
    func preferences(schoolID: String) async throws -> GuardianPreferences { throw HTTPClientError.invalidResponse }
    func updatePreferences(schoolID: String, preferences: GuardianPreferences) async throws -> GuardianPreferences { throw HTTPClientError.invalidResponse }

    func loadContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload {
        throw HTTPClientError.invalidResponse
    }

    func loadProgress(feature: GuardianProgressFeature, schoolID: String, studentID: String, academicYearID: String, periodID: String?) async throws -> GuardianProgressPayload {
        throw HTTPClientError.invalidResponse
    }

    func loadSubjects(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectsResponse {
        throw HTTPClientError.invalidResponse
    }

    func loadSchedule(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicScheduleResponse {
        throw HTTPClientError.invalidResponse
    }

    func loadSubjectDetail(schoolID: String, studentID: String, assignmentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectDetail {
        throw HTTPClientError.invalidResponse
    }
}

private struct UnconfiguredTeacherAttendanceRepository: TeacherAttendanceRepository {
    func load(schoolID: String, assignmentID: String, date: String) async throws -> TeacherAttendanceBook { throw HTTPClientError.networkUnavailable }
    func save(schoolID: String, write: TeacherAttendanceWrite) async throws -> [TeacherAttendanceReceipt] { throw HTTPClientError.networkUnavailable }
}

private struct UnconfiguredTeacherGradesRepository: TeacherGradesRepository {
    func load(schoolID: String, assignmentID: String) async throws -> TeacherGradebook { throw HTTPClientError.networkUnavailable }
    func save(schoolID: String, write: TeacherGradeWrite) async throws -> TeacherGradeReceipt { throw HTTPClientError.networkUnavailable }
}

private struct UnconfiguredTeacherStudentsScheduleRepository: TeacherStudentsScheduleRepository {
    func students(schoolID: String, assignmentID: String) async throws -> [TeacherStudent] {
        throw HTTPClientError.networkUnavailable
    }
    func schedule(schoolID: String, assignment: TeacherAssignment) async throws -> [TeacherScheduleEntry] {
        throw HTTPClientError.networkUnavailable
    }
}

private struct UnconfiguredTeacherContextRepository: TeacherContextRepository {
    func load(schoolID: String) async throws -> [TeacherAssignment] {
        throw HTTPClientError.networkUnavailable
    }
}

private struct UnconfiguredGuardianContextRepository: GuardianContextRepository {
    func load(schoolID: String) async throws -> GuardianMobileContext {
        throw AuthenticationError.networkUnavailable
    }
}

private struct UnconfiguredGuardianDashboardRepository: GuardianDashboardRepository {
    func load(schoolID: String, studentID: String) async throws -> GuardianMobileDashboard {
        throw HTTPClientError.networkUnavailable
    }
}

private struct UnconfiguredStudentDashboardRepository: StudentDashboardRepository {
    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        throw StudentDashboardFailure.networkUnavailable
    }
    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] { throw StudentDashboardFailure.networkUnavailable }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail { throw StudentDashboardFailure.networkUnavailable }
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] { throw StudentDashboardFailure.networkUnavailable }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades { throw StudentDashboardFailure.networkUnavailable }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance { throw StudentDashboardFailure.networkUnavailable }
}

#Preview {
    ContentView(authenticationRepository: UnconfiguredAuthenticationRepository())
}

actor UnconfiguredAuthenticationRepository: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        throw AuthenticationError.networkUnavailable
    }

    func restoreSession() async throws -> AuthenticatedUserSnapshot? {
        throw AuthenticationError.networkUnavailable
    }

    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot {
        throw AuthenticationError.networkUnavailable
    }
    func validAccessToken() async throws -> String { throw AuthenticationError.noActiveSession }
    func logout() async throws { }
    func logoutAll() async throws { }
}

#if DEBUG
private struct UITestTeacherContextRepository: TeacherContextRepository {
    func load(schoolID: String) async throws -> [TeacherAssignment] {
        [TeacherAssignment(
            id: "synthetic-assignment",
            academicYear: .init(id: "synthetic-year", name: "Año sintético"),
            classroom: .init(id: "synthetic-classroom", name: "Curso sintético"),
            subject: .init(id: "synthetic-subject", name: "Matemáticas sintéticas")
        )]
    }
}

private actor UITestAuthenticationRepository: AuthenticationRepository {
    private var user: AuthenticatedUserSnapshot?
    private var activeScenario = "single"

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        try? await Task.sleep(for: .milliseconds(350))
        guard credentials.normalizedEmail != "invalid@demo.lumino",
              credentials.password.count >= 12 else {
            throw AuthenticationError.invalidCredentials
        }
        activeScenario = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ui-test-context-") })?
            .replacingOccurrences(of: "--ui-test-context-", with: "") ?? "single"
        let snapshot = makeSnapshot(scenario: activeScenario, email: credentials.normalizedEmail)
        user = snapshot
        return snapshot
    }

    func restoreSession() async throws -> AuthenticatedUserSnapshot? { user }
    func currentUser() async -> AuthenticatedUserSnapshot? { user }

    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot {
        guard let user else { throw AuthenticationError.sessionExpired }
        return user
    }

    func validAccessToken() async throws -> String {
        guard user != nil else { throw AuthenticationError.noActiveSession }
        return "fixture-access-token"
    }

    func logout() async throws {
        if activeScenario == "logout-storage-failure" {
            throw AuthenticationError.secureStorage
        }
        user = nil
    }
    func logoutAll() async throws { user = nil }

    private func makeSnapshot(scenario: String, email: String) -> AuthenticatedUserSnapshot {
        let profile = MobileUserProfile(
            id: "00000000-0000-0000-0000-000000000002",
            email: email,
            firstName: "Cuenta",
            lastName: "Sintética",
            phone: nil,
            status: "ACTIVE"
        )
        let firstSchool = MobileSchool(
            id: "00000000-0000-0000-0000-000000000001",
            name: "Institución sintética norte",
            isActive: scenario != "suspended"
        )
        let secondSchool = MobileSchool(
            id: "00000000-0000-0000-0000-000000000003",
            name: "Institución sintética sur",
            isActive: true
        )
        var memberships = [MobileMembership(schoolId: firstSchool.id, status: "ACTIVE", school: firstSchool)]
        var roles = [MobileRoleAssignment(role: .teacher, schoolId: firstSchool.id)]

        switch scenario {
        case "student":
            roles = [MobileRoleAssignment(role: .student, schoolId: firstSchool.id)]
        case "guardian":
            roles = [MobileRoleAssignment(role: .guardian, schoolId: firstSchool.id)]
        case "multi-institution":
            memberships.append(MobileMembership(schoolId: secondSchool.id, status: "ACTIVE", school: secondSchool))
            roles.append(MobileRoleAssignment(role: .teacher, schoolId: secondSchool.id))
        case "multi-role":
            roles = [
                MobileRoleAssignment(role: .student, schoolId: firstSchool.id),
                MobileRoleAssignment(role: .teacher, schoolId: firstSchool.id)
            ]
        case "admin-only":
            roles = []
        case "suspended":
            roles = []
        default:
            break
        }

        return AuthenticatedUserSnapshot(
            profile: profile,
            memberships: memberships,
            roles: roles,
            expiresIn: "fixture"
        )
    }
}

private struct UITestStudentDashboardRepository: StudentDashboardRepository {
    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        StudentDashboard(
            student: StudentDashboardProfile(
                firstName: "Synthetic Mobile",
                lastName: "Student",
                schoolName: "Synthetic Mobile School",
                isActive: true
            ),
            enrollments: [
                StudentDashboardEnrollment(
                    academicYearName: "Synthetic School Year 2026",
                    isCurrentAcademicYear: true,
                    classroomName: "Synthetic Mobile 9A",
                    gradeLevel: "9",
                    subjectCount: 1
                )
            ],
            subjects: [
                StudentDashboardSubject(
                    assignmentId: "synthetic-assignment",
                    name: "Synthetic Mobile Mathematics",
                    code: "MAT",
                    classroomName: "Synthetic Mobile 9A",
                    teacherFirstName: "Synthetic",
                    teacherLastName: "Teacher",
                    academicYearName: "Synthetic School Year 2026"
                )
            ],
            schedule: [
                StudentDashboardScheduleEntry(
                    dayOfWeek: 1,
                    startsAt: "08:00:00",
                    endsAt: "09:00:00",
                    room: "Synthetic Room 1",
                    classroomName: "Synthetic Mobile 9A",
                    subjectName: "Synthetic Mobile Mathematics",
                    teacherFirstName: "Synthetic",
                    teacherLastName: "Teacher"
                )
            ],
            tasks: [
                StudentDashboardTask(
                    id: "synthetic-task",
                    title: "Synthetic Mobile Exercise",
                    description: "Synthetic dashboard preview",
                    createdAt: "2026-12-01T08:00:00Z",
                    dueAt: "2026-12-05T08:00:00Z",
                    maxScore: "100",
                    status: "PUBLISHED",
                    studentStatus: "PENDING",
                    academicPeriodName: "Synthetic Period 1",
                    subjectName: "Synthetic Mobile Mathematics",
                    classroomName: "Synthetic Mobile 9A",
                    teacherFirstName: "Synthetic",
                    teacherLastName: "Teacher",
                    submissionStatus: nil,
                    submittedAt: nil
                )
            ],
            events: [
                StudentDashboardEvent(
                    id: "synthetic-event",
                    title: "Synthetic Academic Event",
                    description: nil,
                    startsAt: "2026-12-04T08:00:00Z",
                    endsAt: "2026-12-04T09:00:00Z",
                    location: "Synthetic Room 1",
                    audiences: [
                        StudentDashboardEventAudience(
                            subjectName: "Synthetic Mobile Mathematics",
                            classroomName: "Synthetic Mobile 9A"
                        )
                    ]
                )
            ],
            grades: [
                StudentDashboardGrade(
                    score: "90",
                    maxScore: "100",
                    weight: "1",
                    assessmentName: "Synthetic Assessment",
                    periodName: "Synthetic Period 1",
                    subjectName: "Synthetic Mobile Mathematics",
                    classroomName: "Synthetic Mobile 9A",
                    createdAt: "2026-12-01T08:00:00Z"
                )
            ],
            gradeSummaries: [
                StudentDashboardGradeSummary(
                    periodId: "synthetic-period-1",
                    period: "Synthetic Period 1",
                    weightedAverage: "90"
                )
            ]
        )
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        try await load(context: context).subjects
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail {
        StudentSubjectDetail(
            name: "Synthetic Mobile Mathematics", code: "MAT", classroomName: "Synthetic Mobile 9A", gradeLevel: "9",
            teacherFirstName: "Synthetic", teacherLastName: "Teacher", academicYearName: "Synthetic School Year 2026",
            startsOn: "2026-01-01", endsOn: "2026-12-31", schedule: [], publishedTasks: []
        )
    }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        try await load(context: context).schedule
    }

    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades {
        StudentGrades(
            hasActiveEnrollment: true, academicYearName: "Synthetic School Year 2026", periods: [], items: [], summaries: []
        )
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        StudentAttendance(
            hasActiveEnrollment: true, academicYearName: "Synthetic School Year 2026", periods: [], items: [],
            summary: StudentAttendanceSummary(total: 0, present: 0, absent: 0, late: 0, justified: 0, attendancePercentage: nil)
        )
    }
}
#endif

private struct UnconfiguredTeacherTasksRepository: TeacherTasksRepository {
    func options(schoolID: String, assignmentID: String) async throws -> TeacherTaskOptions { throw HTTPClientError.networkUnavailable }
    func create(schoolID: String, input: TeacherTaskCreate) async throws -> TeacherTask { throw HTTPClientError.networkUnavailable }
    func update(schoolID: String, taskID: String, input: TeacherTaskUpdate) async throws -> TeacherTask { throw HTTPClientError.networkUnavailable }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { throw HTTPClientError.networkUnavailable }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.networkUnavailable }
}

@MainActor
final class MobileFeatureRepositories: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    let messaging: (any MessagingRepository)?
    let finance: (any GuardianFinanceRepository)?
    let reports: (any PublishedReportsRepository)?

    init(authenticationRepository: any AuthenticationRepository) {
        messaging = try? MobileAppDependencies.makeMessagingRepository(authenticationRepository: authenticationRepository)
        finance = try? MobileAppDependencies.makeGuardianFinanceRepository(authenticationRepository: authenticationRepository)
        reports = try? MobileAppDependencies.makePublishedReportsRepository(authenticationRepository: authenticationRepository)
    }
}
