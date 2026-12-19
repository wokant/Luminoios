import Foundation

nonisolated struct GuardianPeriod: Decodable, Equatable, Sendable {
    let id: String
    let name: String
}

nonisolated struct GuardianGrade: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let subjectName: String
    let score: String?
    let maxScore: String?
    let weight: String?
    let periodId: String
}

nonisolated struct GuardianGradeSummary: Decodable, Equatable, Sendable {
    let periodId: String
    let period: String
    let weightedAverage: String
}

nonisolated struct GuardianAttendanceItem: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let date: String
    let status: String
    let subjectName: String?
}

nonisolated struct GuardianAttendanceSummary: Decodable, Equatable, Sendable {
    let status: String
    let count: Int
}

nonisolated struct GuardianGradesResponse: Decodable, Equatable, Sendable {
    let studentId: String
    let academicYearId: String
    let periods: [GuardianPeriod]
    let items: [GuardianGrade]
    let summary: [GuardianGradeSummary]
}

nonisolated struct GuardianAttendanceResponse: Decodable, Equatable, Sendable {
    let studentId: String
    let academicYearId: String
    let periods: [GuardianPeriod]
    let items: [GuardianAttendanceItem]
    let summary: [GuardianAttendanceSummary]
}

nonisolated struct GuardianTaskProgress: Decodable, Equatable, Sendable {
    let total: Int
    let pending: Int
    let overdue: Int
}

nonisolated struct GuardianProgressResponse: Decodable, Equatable, Sendable {
    let studentId: String
    let academicYearId: String
    let grades: [GuardianGradeSummary]
    let attendance: [GuardianAttendanceSummary]
    let tasks: GuardianTaskProgress
}

nonisolated enum GuardianProgressFeature: String, CaseIterable, Sendable {
    case grades, attendance
    case progress = "academic-progress"
}

nonisolated enum GuardianProgressPayload: Equatable, Sendable {
    case grades(GuardianGradesResponse)
    case attendance(GuardianAttendanceResponse)
    case progress(GuardianProgressResponse)

    var scope: (String, String) {
        switch self {
        case let .grades(value): (value.studentId, value.academicYearId)
        case let .attendance(value): (value.studentId, value.academicYearId)
        case let .progress(value): (value.studentId, value.academicYearId)
        }
    }
}

nonisolated protocol GuardianProgressRepository: Sendable {
    func loadProgress(feature: GuardianProgressFeature, schoolID: String, studentID: String, academicYearID: String, periodID: String?) async throws -> GuardianProgressPayload
}

extension GuardianAcademicRemoteRepository: GuardianProgressRepository {
    func loadProgress(feature: GuardianProgressFeature, schoolID: String, studentID: String, academicYearID: String, periodID: String?) async throws -> GuardianProgressPayload {
        try await sendProgress(feature: feature, schoolID: schoolID, studentID: studentID, academicYearID: academicYearID, periodID: periodID)
    }
}

extension GuardianProgressFeature {
    var title: String {
        switch self {
        case .grades: "guardian_grades_title"
        case .attendance: "guardian_attendance_title"
        case .progress: "guardian_progress_title"
        }
    }

    var icon: String {
        switch self {
        case .grades: "list.number"
        case .attendance: "calendar.badge.checkmark"
        case .progress: "chart.bar"
        }
    }
}
