import Foundation

nonisolated struct StudentDashboard: Equatable, Sendable {
    let student: StudentDashboardProfile
    let enrollments: [StudentDashboardEnrollment]
    let subjects: [StudentDashboardSubject]
    let schedule: [StudentDashboardScheduleEntry]
    let tasks: [StudentDashboardTask]
    let events: [StudentDashboardEvent]
    let grades: [StudentDashboardGrade]
    let gradeSummaries: [StudentDashboardGradeSummary]
    let isPartialOfflineSnapshot: Bool
    let offlineSnapshotUpdatedAt: Date?
    let offlineSnapshotIsFresh: Bool?

    init(
        student: StudentDashboardProfile,
        enrollments: [StudentDashboardEnrollment],
        subjects: [StudentDashboardSubject],
        schedule: [StudentDashboardScheduleEntry],
        tasks: [StudentDashboardTask],
        events: [StudentDashboardEvent],
        grades: [StudentDashboardGrade],
        gradeSummaries: [StudentDashboardGradeSummary],
        isPartialOfflineSnapshot: Bool = false,
        offlineSnapshotUpdatedAt: Date? = nil,
        offlineSnapshotIsFresh: Bool? = nil
    ) {
        self.student = student
        self.enrollments = enrollments
        self.subjects = subjects
        self.schedule = schedule
        self.tasks = tasks
        self.events = events
        self.grades = grades
        self.gradeSummaries = gradeSummaries
        self.isPartialOfflineSnapshot = isPartialOfflineSnapshot
        self.offlineSnapshotUpdatedAt = offlineSnapshotUpdatedAt
        self.offlineSnapshotIsFresh = offlineSnapshotIsFresh
    }

    func withOfflineStorageMetadata(downloadedAt: Date) -> StudentDashboard {
        StudentDashboard(
            student: student,
            enrollments: enrollments,
            subjects: subjects,
            schedule: schedule,
            tasks: tasks,
            events: events,
            grades: grades,
            gradeSummaries: gradeSummaries,
            offlineSnapshotUpdatedAt: downloadedAt,
            offlineSnapshotIsFresh: true
        )
    }
}

nonisolated struct StudentDashboardProfile: Equatable, Sendable {
    let firstName: String
    let lastName: String
    let schoolName: String
    let isActive: Bool
}

nonisolated struct StudentDashboardEnrollment: Equatable, Sendable {
    let academicYearName: String
    let isCurrentAcademicYear: Bool
    let classroomName: String
    let gradeLevel: String?
    let subjectCount: Int
}

nonisolated struct StudentDashboardSubject: Equatable, Sendable {
    let assignmentId: String
    let name: String
    let code: String?
    let classroomName: String
    let teacherFirstName: String
    let teacherLastName: String
    let academicYearName: String
}

nonisolated struct StudentSubjectDetail: Equatable, Sendable {
    let name: String
    let code: String?
    let classroomName: String
    let gradeLevel: String?
    let teacherFirstName: String
    let teacherLastName: String
    let academicYearName: String
    let startsOn: String
    let endsOn: String
    let schedule: [StudentSubjectScheduleEntry]
    let publishedTasks: [StudentSubjectTask]
}

nonisolated struct StudentSubjectScheduleEntry: Equatable, Sendable {
    let dayOfWeek: Double
    let startsAt: String
    let endsAt: String
    let room: String?
}

nonisolated struct StudentSubjectTask: Equatable, Sendable {
    let title: String
    let dueAt: String?
    let maxScore: String
}

nonisolated struct StudentDashboardScheduleEntry: Equatable, Sendable {
    let dayOfWeek: Double
    let startsAt: String
    let endsAt: String
    let room: String?
    let classroomName: String
    let subjectName: String
    let teacherFirstName: String
    let teacherLastName: String
}

nonisolated struct StudentDashboardTask: Equatable, Sendable {
    let id: String
    let title: String
    let description: String?
    let createdAt: String
    let dueAt: String?
    let maxScore: String
    let status: String
    let studentStatus: String
    let academicPeriodName: String
    let subjectName: String
    let classroomName: String
    let teacherFirstName: String
    let teacherLastName: String
    let submissionStatus: String?
    let submittedAt: String?
}

nonisolated struct StudentDashboardEventAudience: Equatable, Sendable {
    let subjectName: String
    let classroomName: String
}

nonisolated struct StudentDashboardEvent: Equatable, Sendable {
    let id: String
    let title: String
    let description: String?
    let startsAt: String
    let endsAt: String
    let location: String?
    let audiences: [StudentDashboardEventAudience]
}

nonisolated struct StudentDashboardGrade: Equatable, Sendable {
    let score: String?
    let maxScore: String?
    let weight: String?
    let assessmentName: String
    let periodName: String
    let subjectName: String
    let classroomName: String
    let createdAt: String
}

nonisolated struct StudentDashboardGradeSummary: Equatable, Sendable {
    let periodId: String
    let period: String
    let weightedAverage: String
}

nonisolated struct StudentAcademicPeriod: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let startsOn: String
    let endsOn: String
    let isClosed: Bool
}

nonisolated struct StudentGrades: Equatable, Sendable {
    let hasActiveEnrollment: Bool
    let academicYearName: String?
    let periods: [StudentAcademicPeriod]
    let items: [StudentGradeItem]
    let summaries: [StudentDashboardGradeSummary]
    let isOfflineSnapshot: Bool
    let offlineSnapshotUpdatedAt: Date?
    let offlineSnapshotIsFresh: Bool?
    let offlineSnapshotPeriodId: String?

    init(
        hasActiveEnrollment: Bool,
        academicYearName: String?,
        periods: [StudentAcademicPeriod],
        items: [StudentGradeItem],
        summaries: [StudentDashboardGradeSummary],
        isOfflineSnapshot: Bool = false,
        offlineSnapshotUpdatedAt: Date? = nil,
        offlineSnapshotIsFresh: Bool? = nil,
        offlineSnapshotPeriodId: String? = nil
    ) {
        self.hasActiveEnrollment = hasActiveEnrollment
        self.academicYearName = academicYearName
        self.periods = periods
        self.items = items
        self.summaries = summaries
        self.isOfflineSnapshot = isOfflineSnapshot
        self.offlineSnapshotUpdatedAt = offlineSnapshotUpdatedAt
        self.offlineSnapshotIsFresh = offlineSnapshotIsFresh
        self.offlineSnapshotPeriodId = offlineSnapshotPeriodId
    }
}

nonisolated struct StudentGradeItem: Equatable, Sendable, Identifiable {
    let id: String
    let score: String?
    let comment: String?
    let maxScore: String?
    let assessmentName: String
    let periodName: String
    let subjectName: String
    let classroomName: String
    let teacherName: String
    let createdAt: String
    let weight: String?
    let subjectCode: String?

    init(
        id: String,
        score: String?,
        comment: String?,
        maxScore: String?,
        assessmentName: String,
        periodName: String,
        subjectName: String,
        classroomName: String,
        teacherName: String,
        createdAt: String,
        weight: String? = nil,
        subjectCode: String? = nil
    ) {
        self.id = id
        self.score = score
        self.comment = comment
        self.maxScore = maxScore
        self.assessmentName = assessmentName
        self.periodName = periodName
        self.subjectName = subjectName
        self.classroomName = classroomName
        self.teacherName = teacherName
        self.createdAt = createdAt
        self.weight = weight
        self.subjectCode = subjectCode
    }
}

nonisolated struct StudentAttendance: Equatable, Sendable {
    let hasActiveEnrollment: Bool
    let academicYearName: String?
    let periods: [StudentAcademicPeriod]
    let items: [StudentAttendanceItem]
    let summary: StudentAttendanceSummary
    let isOfflineSnapshot: Bool
    let offlineSnapshotUpdatedAt: Date?
    let offlineSnapshotIsFresh: Bool
    let offlineSnapshotPeriodId: String?

    init(
        hasActiveEnrollment: Bool,
        academicYearName: String?,
        periods: [StudentAcademicPeriod],
        items: [StudentAttendanceItem],
        summary: StudentAttendanceSummary,
        isOfflineSnapshot: Bool = false,
        offlineSnapshotUpdatedAt: Date? = nil,
        offlineSnapshotIsFresh: Bool = false,
        offlineSnapshotPeriodId: String? = nil
    ) {
        self.hasActiveEnrollment = hasActiveEnrollment
        self.academicYearName = academicYearName
        self.periods = periods
        self.items = items
        self.summary = summary
        self.isOfflineSnapshot = isOfflineSnapshot
        self.offlineSnapshotUpdatedAt = offlineSnapshotUpdatedAt
        self.offlineSnapshotIsFresh = offlineSnapshotIsFresh
        self.offlineSnapshotPeriodId = offlineSnapshotPeriodId
    }
}

nonisolated struct StudentAttendanceFilters: Equatable, Sendable {
    let from: String?
    let to: String?
    let academicPeriodId: String?
    let subjectId: String?
    let status: String?

    init(from: String? = nil, to: String? = nil, academicPeriodId: String? = nil, subjectId: String? = nil, status: String? = nil) {
        self.from = from
        self.to = to
        self.academicPeriodId = academicPeriodId
        self.subjectId = subjectId
        self.status = status
    }
}

nonisolated struct StudentAttendanceItem: Equatable, Sendable, Identifiable {
    let id: String
    let attendanceDate: String
    let status: String
    let note: String?
    let subjectName: String
    let teacherName: String
}

nonisolated struct StudentAttendanceSummary: Equatable, Sendable {
    let total: Double
    let present: Double
    let absent: Double
    let late: Double
    let justified: Double
    let attendancePercentage: Double?
}

nonisolated struct StudentDashboardContext: Equatable, Sendable {
    let schoolId: String
    let academicYearId: String?
    /// A persisted UI selection used only to equality-check signed offline claims.
    /// It is never used to derive user, student, role, or institution authority.
    let offlineSelectionHint: PortalContext?

    init(
        schoolId: String,
        academicYearId: String? = nil,
        offlineSelectionHint: PortalContext? = nil
    ) {
        self.schoolId = schoolId
        self.academicYearId = academicYearId
        self.offlineSelectionHint = offlineSelectionHint
    }
}

nonisolated enum StudentDashboardEmptyReason: Equatable, Sendable {
    case noEnrollment
}

nonisolated enum StudentDashboardFailure: Error, Equatable, Sendable {
    case networkUnavailable
    case unauthorized
    case institutionAccessDenied
    case invalidAcademicYear
    case server
    case rateLimited
    case secureStorage
    case unexpected
}

nonisolated protocol StudentDashboardRepository: Sendable {
    func load(context: StudentDashboardContext) async throws -> StudentDashboard
    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject]
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry]
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance
}

extension StudentDashboardRepository {
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades {
        throw StudentDashboardFailure.unexpected
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance {
        throw StudentDashboardFailure.unexpected
    }

    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        try await load(context: context).schedule
    }

    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        try await load(context: context).subjects
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail {
        throw StudentDashboardFailure.unexpected
    }
}

nonisolated struct LoadStudentGrades: Sendable {
    private let repository: any StudentDashboardRepository
    init(repository: any StudentDashboardRepository) { self.repository = repository }
    func callAsFunction(context: StudentDashboardContext, academicPeriodId: String? = nil) async throws -> StudentGrades {
        try await repository.loadGrades(context: context, academicPeriodId: academicPeriodId)
    }
}

nonisolated struct LoadStudentAttendance: Sendable {
    private let repository: any StudentDashboardRepository
    init(repository: any StudentDashboardRepository) { self.repository = repository }
    func callAsFunction(context: StudentDashboardContext, filters: StudentAttendanceFilters = StudentAttendanceFilters()) async throws -> StudentAttendance {
        try await repository.loadAttendance(context: context, filters: filters)
    }
}

nonisolated struct LoadStudentSubjects: Sendable {
    private let repository: any StudentDashboardRepository
    init(repository: any StudentDashboardRepository) { self.repository = repository }
    func callAsFunction(context: StudentDashboardContext) async throws -> [StudentDashboardSubject] {
        try await repository.loadSubjects(context: context)
    }
}

nonisolated struct LoadStudentSchedule: Sendable {
    private let repository: any StudentDashboardRepository

    init(repository: any StudentDashboardRepository) { self.repository = repository }

    func callAsFunction(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry] {
        try await repository.loadSchedule(context: context)
    }
}

nonisolated struct LoadStudentDashboard: Sendable {
    private let repository: any StudentDashboardRepository

    init(repository: any StudentDashboardRepository) {
        self.repository = repository
    }

    func callAsFunction(context: StudentDashboardContext) async throws -> StudentDashboard {
        try await repository.load(context: context)
    }
}

nonisolated struct LoadStudentSubjectDetail: Sendable {
    private let repository: any StudentDashboardRepository

    init(repository: any StudentDashboardRepository) { self.repository = repository }

    func callAsFunction(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail {
        try await repository.loadSubjectDetail(context: context, assignmentId: assignmentId)
    }
}
