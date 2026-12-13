import Foundation

// Shapes for the existing academic API. Shared nested DTOs live separately from feature response DTOs.

nonisolated struct ApiStudentAttendanceResponseDto: Decodable, Sendable {
    let enrollment: ApiStudentAcademicContextEnrollmentDto?
    let academicYear: ApiStudentAcademicYearNameDto?
    let periods: [ApiStudentGradeAcademicPeriodDto]
    let items: [ApiStudentAttendanceItemDto]
    let summary: ApiStudentAttendanceSummaryDto
}
nonisolated struct ApiStudentAttendanceItemDto: Decodable, Sendable {
    let id: String
    let attendanceDate: String
    let status: String
    let note: String?
    let teachingAssignment: ApiStudentAttendanceTeachingAssignmentDto
}
nonisolated struct ApiStudentAttendanceTeachingAssignmentDto: Decodable, Sendable {
    let id: String
    let subject: ApiStudentSubjectDto
    let teacher: ApiStudentAttendanceTeacherDto
}
nonisolated struct ApiStudentAttendanceTeacherDto: Decodable, Sendable {
    let user: ApiStudentTeacherUserDto
}
nonisolated struct ApiStudentAttendanceSummaryDto: Decodable, Sendable {
    let total: Double
    let present: Double
    let absent: Double
    let late: Double
    let justified: Double
    let attendancePercentage: Double?
}
