#if DEBUG
import SwiftUI

enum StudentAcademicPreviewScenario: Equatable {
    case loading
    case content
    case empty
    case unavailable
    case offline
}

nonisolated enum StudentAcademicPreviewFixtures {
    static let context = StudentDashboardContext(schoolId: "preview-school", academicYearId: "preview-year")
    static let updatedAt = Date(timeIntervalSince1970: 1_780_000_000)

    static let offlineStatus = OfflineSnapshotPreviewStatus(
        isOffline: true,
        authorizationValidatedAt: updatedAt.addingTimeInterval(-600),
        updatedAt: updatedAt,
        isFresh: false
    )

    static let subject = StudentDashboardSubject(
        assignmentId: "preview-subject-01",
        name: "Ciencias naturales",
        code: "CN-01",
        classroomName: "Grado 8 · Grupo A",
        teacherFirstName: "Docente",
        teacherLastName: "Sintético",
        academicYearName: "Año académico de prueba"
    )

    static let periods = [
        StudentAcademicPeriod(id: "preview-period-1", name: "Periodo 1", startsOn: "2026-01-15", endsOn: "2026-04-15", isClosed: false),
        StudentAcademicPeriod(id: "preview-period-2", name: "Periodo 2", startsOn: "2026-04-16", endsOn: "2026-07-15", isClosed: false)
    ]

    static let schedule = (1...7).map { day in
        StudentDashboardScheduleEntry(
            dayOfWeek: Double(day), startsAt: "08:00", endsAt: "09:00", room: "Aula 204",
            classroomName: "Grado 8 · Grupo A", subjectName: "Ciencias naturales",
            teacherFirstName: "Docente", teacherLastName: "Sintético"
        )
    }

    static let grades = StudentGrades(
        hasActiveEnrollment: true,
        academicYearName: "Año académico de prueba",
        periods: periods,
        items: [StudentGradeItem(
            id: "preview-grade-01", score: "4.5", comment: "Actividad sintética", maxScore: "5.0",
            assessmentName: "Laboratorio de prueba", periodName: "Periodo 1", subjectName: "Ciencias naturales",
            classroomName: "Grado 8 · Grupo A", teacherName: "Docente Sintético", createdAt: "2026-03-10T09:00:00Z"
        )],
        summaries: [StudentDashboardGradeSummary(periodId: "preview-period-1", period: "Periodo 1", weightedAverage: "4.5")]
    )

    static let attendance = StudentAttendance(
        hasActiveEnrollment: true,
        academicYearName: "Año académico de prueba",
        periods: periods,
        items: [StudentAttendanceItem(
            id: "preview-attendance-01", attendanceDate: "2026-03-10", status: "PRESENT",
            note: nil, subjectName: "Ciencias naturales", teacherName: "Docente Sintético"
        )],
        summary: StudentAttendanceSummary(total: 10, present: 9, absent: 1, late: 0, justified: 0, attendancePercentage: 90)
    )

    static func dashboard(isOffline: Bool = false, hasEnrollment: Bool = true) -> StudentDashboard {
        let entries = hasEnrollment ? schedule : []
        let subjects = hasEnrollment ? [subject] : []
        return StudentDashboard(
            student: StudentDashboardProfile(firstName: "Estudiante", lastName: "Sintético", schoolName: "Institución de prueba", isActive: true),
            enrollments: hasEnrollment ? [StudentDashboardEnrollment(
                academicYearName: "Año académico de prueba", isCurrentAcademicYear: true,
                classroomName: "Grado 8 · Grupo A", gradeLevel: "8", subjectCount: 1
            )] : [],
            subjects: subjects,
            schedule: entries,
            tasks: [],
            events: [],
            grades: [],
            gradeSummaries: [],
            isPartialOfflineSnapshot: isOffline,
            offlineSnapshotUpdatedAt: isOffline ? updatedAt : nil,
            offlineSnapshotIsFresh: isOffline ? false : nil
        )
    }
}

struct StudentAcademicPreviewRepository: StudentDashboardRepository {
    let scenario: StudentAcademicPreviewScenario

    private func pauseIfLoading() async throws {
        if scenario == .loading {
            try await Task.sleep(nanoseconds: 30_000_000_000)
        }
        if scenario == .unavailable {
            throw StudentDashboardFailure.networkUnavailable
        }
    }

    func load(context: StudentDashboardContext) async throws -> StudentDashboard {
        try await pauseIfLoading()
        return StudentAcademicPreviewFixtures.dashboard(
            isOffline: scenario == .offline,
            hasEnrollment: scenario != .empty
        )
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        try await pauseIfLoading()
        return scenario == .empty ? [] : [StudentAcademicPreviewFixtures.subject]
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail {
        try await pauseIfLoading()
        return StudentSubjectDetail(
            name: StudentAcademicPreviewFixtures.subject.name,
            code: StudentAcademicPreviewFixtures.subject.code,
            classroomName: StudentAcademicPreviewFixtures.subject.classroomName,
            gradeLevel: "8",
            teacherFirstName: "Docente", teacherLastName: "Sintético",
            academicYearName: "Año académico de prueba", startsOn: "2026-01-15", endsOn: "2026-11-30",
            schedule: [StudentSubjectScheduleEntry(dayOfWeek: 1, startsAt: "08:00", endsAt: "09:00", room: "Aula 204")],
            publishedTasks: []
        )
    }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        try await pauseIfLoading()
        return scenario == .empty ? [] : StudentAcademicPreviewFixtures.schedule
    }

    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades {
        try await pauseIfLoading()
        if scenario == .empty {
            return StudentGrades(hasActiveEnrollment: false, academicYearName: nil, periods: [], items: [], summaries: [])
        }
        let fixture = StudentAcademicPreviewFixtures.grades
        return StudentGrades(
            hasActiveEnrollment: fixture.hasActiveEnrollment,
            academicYearName: fixture.academicYearName,
            periods: fixture.periods,
            items: fixture.items,
            summaries: fixture.summaries,
            isOfflineSnapshot: scenario == .offline,
            offlineSnapshotUpdatedAt: scenario == .offline ? StudentAcademicPreviewFixtures.updatedAt : nil,
            offlineSnapshotIsFresh: scenario == .offline ? false : nil,
            offlineSnapshotPeriodId: scenario == .offline ? "preview-period-1" : nil
        )
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        try await pauseIfLoading()
        let fixture = StudentAcademicPreviewFixtures.attendance
        return StudentAttendance(
            hasActiveEnrollment: scenario != .empty,
            academicYearName: scenario == .empty ? nil : fixture.academicYearName,
            periods: scenario == .empty ? [] : fixture.periods,
            items: scenario == .empty ? [] : fixture.items,
            summary: scenario == .empty
                ? StudentAttendanceSummary(total: 0, present: 0, absent: 0, late: 0, justified: 0, attendancePercentage: nil)
                : fixture.summary,
            isOfflineSnapshot: scenario == .offline,
            offlineSnapshotUpdatedAt: scenario == .offline ? StudentAcademicPreviewFixtures.updatedAt : nil,
            offlineSnapshotIsFresh: scenario != .offline,
            offlineSnapshotPeriodId: scenario == .offline ? "preview-period-1" : nil
        )
    }
}

@MainActor
struct StudentAcademicPreviewHost<Content: View>: View {
    @StateObject private var models: StudentAcademicViewModels
    private let content: (StudentAcademicViewModels) -> Content
    private let scenario: StudentAcademicPreviewScenario
    private let loadsDashboard: Bool

    init(
        scenario: StudentAcademicPreviewScenario,
        loadsDashboard: Bool = false,
        @ViewBuilder content: @escaping (StudentAcademicViewModels) -> Content
    ) {
        self.scenario = scenario
        self.loadsDashboard = loadsDashboard
        self.content = content
        _models = StateObject(wrappedValue: StudentAcademicViewModels(repository: StudentAcademicPreviewRepository(scenario: scenario)))
    }

    var body: some View {
        content(models)
            .environment(\.offlineSnapshotPreviewStatus, scenario == .offline ? StudentAcademicPreviewFixtures.offlineStatus : nil)
            .task {
                guard loadsDashboard else { return }
                await models.dashboard.load(context: StudentAcademicPreviewFixtures.context)
            }
    }
}

private enum StudentContextPreviewFixtures {
    static let profile = MobileUserProfile(
        id: "preview-profile", email: "student@example.invalid", firstName: "Estudiante",
        lastName: "Sintético", phone: nil, status: "ACTIVE"
    )

    static let institutionSnapshot = AuthenticatedUserSnapshot(
        profile: profile,
        memberships: [
            membership(id: "preview-school-a", name: "Institución de prueba Norte"),
            membership(id: "preview-school-b", name: "Institución de prueba Sur")
        ],
        roles: [
            MobileRoleAssignment(role: .student, schoolId: "preview-school-a"),
            MobileRoleAssignment(role: .teacher, schoolId: "preview-school-a"),
            MobileRoleAssignment(role: .guardian, schoolId: "preview-school-b")
        ],
        expiresIn: "15m"
    )

    static let roleSnapshot = AuthenticatedUserSnapshot(
        profile: profile,
        memberships: [membership(id: "preview-school-a", name: "Institución de prueba Norte")],
        roles: [
            MobileRoleAssignment(role: .student, schoolId: "preview-school-a"),
            MobileRoleAssignment(role: .teacher, schoolId: "preview-school-a")
        ],
        expiresIn: "15m"
    )

    private static func membership(id: String, name: String) -> MobileMembership {
        MobileMembership(
            schoolId: id,
            status: "ACTIVE",
            school: MobileSchool(id: id, name: name, isActive: true)
        )
    }
}

private struct StudentContextPreviewAuthenticationRepository: AuthenticationRepository {
    let snapshot: AuthenticatedUserSnapshot

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { snapshot }
    func currentUser() async -> AuthenticatedUserSnapshot? { snapshot }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { snapshot }
    func invalidateSession(ifAccessToken token: String) async throws {}
    func logout() async throws {}
    func logoutAll() async throws {}
}

private struct StudentContextPreviewPreferenceStore: PortalContextPreferenceStore {
    func load(profileID: String) -> PortalContext? { nil }
    func uniqueSavedContextHint() -> PortalContext? { nil }
    func save(_ context: PortalContext) {}
    func clear(profileID: String) {}
}

private struct StudentContextPreviewOfflineAuthenticationRepository: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.networkUnavailable }
    func invalidateSession(ifAccessToken token: String) async throws {}
    func logout() async throws {}
    func logoutAll() async throws {}
}

@MainActor
struct InstitutionSelectionPreviewHost: View {
    @StateObject private var router: AppRouter

    init() {
        let router = AppRouter(
            authenticationRepository: StudentContextPreviewAuthenticationRepository(snapshot: StudentContextPreviewFixtures.institutionSnapshot),
            preferenceStore: StudentContextPreviewPreferenceStore()
        )
        router.completeStartup(with: StudentContextPreviewFixtures.institutionSnapshot)
        _router = StateObject(wrappedValue: router)
    }

    var body: some View {
        NavigationStack { InstitutionSelectionView(router: router) }
    }
}

@MainActor
struct RoleSelectionPreviewHost: View {
    @StateObject private var router: AppRouter

    init() {
        let router = AppRouter(
            authenticationRepository: StudentContextPreviewAuthenticationRepository(snapshot: StudentContextPreviewFixtures.roleSnapshot),
            preferenceStore: StudentContextPreviewPreferenceStore()
        )
        router.completeStartup(with: StudentContextPreviewFixtures.roleSnapshot)
        _router = StateObject(wrappedValue: router)
    }

    var body: some View {
        NavigationStack { RoleSelectionView(router: router) }
    }
}

@MainActor
struct NoAuthorizedContextPreviewHost: View {
    @StateObject private var router: AppRouter

    init() {
        let unavailableSnapshot = AuthenticatedUserSnapshot(
            profile: StudentContextPreviewFixtures.profile,
            memberships: [],
            roles: [],
            expiresIn: "15m"
        )
        let router = AppRouter(
            authenticationRepository: StudentContextPreviewAuthenticationRepository(snapshot: unavailableSnapshot),
            preferenceStore: StudentContextPreviewPreferenceStore()
        )
        router.completeStartup(with: unavailableSnapshot)
        _router = StateObject(wrappedValue: router)
    }

    var body: some View {
        NavigationStack { NoAuthorizedContextView(router: router) }
    }
}

@MainActor
struct ContextErrorPreviewHost: View {
    @StateObject private var router: AppRouter

    init() {
        let router = AppRouter(
            authenticationRepository: StudentContextPreviewOfflineAuthenticationRepository(),
            preferenceStore: StudentContextPreviewPreferenceStore()
        )
        router.completeStartup(with: StudentContextPreviewFixtures.roleSnapshot)
        _router = StateObject(wrappedValue: router)
    }

    var body: some View {
        NavigationStack { ContextErrorView(router: router) }
            .task { router.retryContextResolution() }
    }
}

#endif
