import Foundation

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
