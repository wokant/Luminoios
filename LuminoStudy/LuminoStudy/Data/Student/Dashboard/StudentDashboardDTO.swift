import Foundation

// Shapes for the existing academic API. Shared nested DTOs live separately from feature response DTOs.

nonisolated struct ApiStudentClassroomAssignmentDto: Decodable, Sendable {
    let id: String
    let subject: ApiStudentSubjectDto
    let teacher: ApiStudentTeacherDto
}
nonisolated struct ApiStudentClassroomDto: Decodable, Sendable {
    let id: String
    let name: String
    let gradeLevel: String?
    let teachingAssignments: [ApiStudentClassroomAssignmentDto]
}
nonisolated struct ApiStudentDashboardResponseDto: Decodable, Sendable {
    let news: [StudentDashboardNews]?
    let student: ApiStudentProfileDto
    let enrollments: [ApiStudentEnrollmentDto]
    let subjects: [ApiStudentDashboardSubjectDto]
    let schedule: [ApiStudentScheduleDto]
    let tasks: [ApiStudentTaskDto]
    let events: [ApiStudentEventDto]
    let grades: [ApiStudentGradeDto]
    let summary: [ApiStudentGradeSummaryDto]
}
nonisolated struct ApiStudentDashboardSubjectDto: Decodable, Sendable {
    let id: String
    let name: String
    let code: String?
    let assignmentId: String
    let classroom: ApiStudentClassroomDto
    let classroomId: String
    let teacher: ApiStudentTeacherUserDto
    let academicYear: ApiStudentAcademicYearDto
    var iconKey: String? = nil
    var colorKey: String? = nil
}
nonisolated struct ApiStudentEnrollmentDto: Decodable, Sendable {
    let id: String
    let academicYear: ApiStudentAcademicYearDto
    let classroom: ApiStudentClassroomDto
}
nonisolated struct ApiStudentEventAudienceDto: Decodable, Sendable {
    let subject: ApiStudentEventSubjectDto
    let classroom: ApiStudentEventClassroomDto
}
nonisolated struct ApiStudentEventClassroomDto: Decodable, Sendable {
    let name: String
}
nonisolated struct ApiStudentEventDto: Decodable, Sendable {
    let id: String
    let title: String
    let description: String?
    let startsAt: String
    let endsAt: String
    let location: String?
    let audiences: [ApiStudentEventTeachingAssignmentDto]
}
nonisolated struct ApiStudentEventSubjectDto: Decodable, Sendable {
    let name: String
}
nonisolated struct ApiStudentEventTeachingAssignmentDto: Decodable, Sendable {
    let teachingAssignment: ApiStudentEventAudienceDto
}
nonisolated struct ApiStudentProfileDto: Decodable, Sendable {
    let firstName: String
    let lastName: String
    let isActive: Bool
    let school: ApiStudentSchoolDto
}
nonisolated struct ApiStudentSchoolDto: Decodable, Sendable {
    let name: String
}
nonisolated struct ApiStudentTaskAcademicPeriodDto: Decodable, Sendable {
    let id: String
    let name: String
    let isClosed: Bool
}
nonisolated struct ApiStudentTaskDto: Decodable, Sendable {
    let id: String
    let title: String
    let description: String?
    let createdAt: String
    let dueAt: String?
    let maxScore: String
    let status: String
    let studentStatus: String
    let academicPeriod: ApiStudentTaskAcademicPeriodDto
    let teachingAssignment: ApiStudentTaskTeachingAssignmentDto
    let submission: ApiStudentTaskSubmissionDto?
}
nonisolated struct ApiStudentTaskSubmissionDto: Decodable, Sendable {
    let submittedAt: String
    let status: String
}
