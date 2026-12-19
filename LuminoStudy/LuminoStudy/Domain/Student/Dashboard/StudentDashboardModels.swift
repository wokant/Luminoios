import Foundation

nonisolated struct StudentDashboardNews: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let content: String
    let publishedAt: String?
}

nonisolated struct StudentDashboard: Equatable, Sendable {
    let student: StudentDashboardProfile
    let enrollments: [StudentDashboardEnrollment]
    let subjects: [StudentDashboardSubject]
    let schedule: [StudentDashboardScheduleEntry]
    let tasks: [StudentDashboardTask]
    let events: [StudentDashboardEvent]
    let grades: [StudentDashboardGrade]
    let gradeSummaries: [StudentDashboardGradeSummary]
    let news: [StudentDashboardNews]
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
        news: [StudentDashboardNews] = [],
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
        self.news = news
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

nonisolated struct StudentDashboardScheduleEntry: Equatable, Sendable {
    let dayOfWeek: Double
    let startsAt: String
    let endsAt: String
    let room: String?
    let classroomName: String
    let subjectName: String
    let teacherFirstName: String
    let teacherLastName: String
    var iconKey: String? = nil
    var colorKey: String? = nil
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
