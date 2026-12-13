import Foundation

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
