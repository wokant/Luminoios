import Foundation

// DTOs derived from the locally stored OpenAPI R3 contract (origin/develop merge 2f858626).
// Keep API decimal values as strings; dashboard responses omit unused personal/free-text data.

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
}

nonisolated struct ApiStudentSubjectAcademicYearDto: Decodable, Sendable {
    let id: String
    let name: String
}

nonisolated struct ApiStudentSubjectResponseDto: Decodable, Sendable {
    let id: String
    let name: String
    let code: String?
    let assignmentId: String
    let classroom: ApiStudentSubjectClassroomDto
    let classroomId: String
    let teacher: ApiStudentTeacherUserDto
    let academicYear: ApiStudentSubjectAcademicYearDto
}

nonisolated struct ApiStudentSubjectDetailDto: Decodable, Sendable {
    let id: String
    let subject: ApiStudentSubjectDto
    let classroom: ApiStudentSubjectClassroomDto
    let academicYear: ApiStudentAcademicYearDto
    let teacher: ApiStudentTeacherUserDto
    let scheduleEntries: [ApiStudentSubjectScheduleDto]
    let tasks: [ApiStudentSubjectTaskDto]
}

nonisolated struct ApiStudentSubjectClassroomDto: Decodable, Sendable {
    let id: String
    let name: String
    let gradeLevel: String?
}

nonisolated struct ApiStudentSubjectScheduleDto: Decodable, Sendable {
    let id: String
    let dayOfWeek: Double
    let startsAt: String
    let endsAt: String
    let room: String?
}

nonisolated struct ApiStudentSubjectTaskDto: Decodable, Sendable {
    let id: String
    let title: String
    let dueAt: String?
    let maxScore: String
    let status: String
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

nonisolated struct ApiStudentGradesResponseDto: Decodable, Sendable {
    let enrollment: ApiStudentAcademicContextEnrollmentDto?
    let academicYear: ApiStudentAcademicYearNameDto?
    let periods: [ApiStudentGradeAcademicPeriodDto]
    let items: [ApiStudentGradeItemDto]
    let summary: [ApiStudentGradeSummaryDto]
}

nonisolated struct ApiStudentGradeItemDto: Decodable, Sendable {
    let id: String
    let score: String?
    let comment: String?
    let enrollment: ApiStudentGradeEnrollmentDto
    let assessment: ApiStudentGradeAssessmentDto
}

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

nonisolated struct ApiStudentProfileDto: Decodable, Sendable {
    let firstName: String
    let lastName: String
    let isActive: Bool
    let school: ApiStudentSchoolDto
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
}

nonisolated struct ApiStudentScheduleTeachingAssignmentDto: Decodable, Sendable {
    let id: String
    let subject: ApiStudentScheduleSubjectDto
    let teacher: ApiStudentTeacherDto
}

nonisolated struct ApiStudentSchoolDto: Decodable, Sendable {
    let name: String
}

nonisolated struct ApiStudentSubjectDto: Decodable, Sendable {
    let id: String
    let name: String
    let code: String?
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
