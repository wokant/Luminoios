import Foundation

// Shapes for the existing academic API. Shared nested DTOs live separately from feature response DTOs.

nonisolated struct ApiStudentAcademicYearDto: Decodable, Sendable {
    let id: String
    let name: String
    let startsOn: String
    let endsOn: String
    let isCurrent: Bool
}
nonisolated struct ApiStudentAcademicYearNameDto: Decodable, Sendable {
    let id: String
    let name: String
}
nonisolated struct ApiStudentGradeAssessmentDto: Decodable, Sendable {
    let id: String
    let name: String
    let createdAt: String
    let weight: String?
    let maxScore: String?
    let academicPeriod: ApiStudentGradeAssessmentPeriodDto
    let teachingAssignment: ApiStudentTaskTeachingAssignmentDto
}
nonisolated struct ApiStudentGradeAssessmentPeriodDto: Decodable, Sendable {
    let id: String
    let name: String
}
nonisolated struct ApiStudentGradeDto: Decodable, Sendable {
    let id: String
    let score: String?
    let enrollment: ApiStudentGradeEnrollmentDto
    let assessment: ApiStudentGradeAssessmentDto
}
nonisolated struct ApiStudentGradeEnrollmentDto: Decodable, Sendable {
    let id: String
    let academicYear: ApiStudentAcademicYearNameDto
    let classroom: ApiStudentScheduleClassroomDto
}
nonisolated struct ApiStudentGradeSummaryDto: Decodable, Sendable {
    let periodId: String
    let period: String
    let weightedAverage: String
}
nonisolated struct ApiStudentAcademicContextClassroomDto: Decodable, Sendable {
    let id: String
    let name: String
    let gradeLevel: String?
}
nonisolated struct ApiStudentAcademicContextEnrollmentDto: Decodable, Sendable {
    let id: String
    let academicYear: ApiStudentAcademicYearNameDto
    let classroom: ApiStudentAcademicContextClassroomDto
}
nonisolated struct ApiStudentGradeAcademicPeriodDto: Decodable, Sendable {
    let id: String
    let name: String
    let startsOn: String
    let endsOn: String
    let isClosed: Bool
}
nonisolated struct ApiStudentScheduleClassroomDto: Decodable, Sendable {
    let id: String
    let name: String
}
nonisolated struct ApiStudentScheduleDto: Decodable, Sendable {
    let id: String
    let dayOfWeek: Double
    let startsAt: String
    let endsAt: String
    let room: String?
    let classroom: ApiStudentScheduleClassroomDto
    let teachingAssignment: ApiStudentScheduleTeachingAssignmentDto
}
nonisolated struct ApiStudentScheduleSubjectDto: Decodable, Sendable {
    let id: String
    let name: String
    var iconKey: String? = nil
    var colorKey: String? = nil
}
nonisolated struct ApiStudentScheduleTeachingAssignmentDto: Decodable, Sendable {
    let id: String
    let subject: ApiStudentScheduleSubjectDto
    let teacher: ApiStudentTeacherDto
}
nonisolated struct ApiStudentSubjectDto: Decodable, Sendable {
    let id: String
    let name: String
    let code: String?
    var iconKey: String? = nil
    var colorKey: String? = nil
}
nonisolated struct ApiStudentTaskTeachingAssignmentDto: Decodable, Sendable {
    let id: String
    let subject: ApiStudentSubjectDto
    let classroom: ApiStudentScheduleClassroomDto
    let teacher: ApiStudentTeacherDto
}
nonisolated struct ApiStudentTeacherDto: Decodable, Sendable {
    let user: ApiStudentTeacherUserDto
}
nonisolated struct ApiStudentTeacherUserDto: Decodable, Sendable {
    let firstName: String
    let lastName: String
}
