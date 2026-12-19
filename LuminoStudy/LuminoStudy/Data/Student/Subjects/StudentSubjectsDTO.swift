import Foundation

// Shapes for the existing academic API. Shared nested DTOs live separately from feature response DTOs.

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
    var iconKey: String? = nil
    var colorKey: String? = nil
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
