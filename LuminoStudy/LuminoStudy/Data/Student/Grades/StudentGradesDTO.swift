import Foundation

// Shapes for the existing academic API. Shared nested DTOs live separately from feature response DTOs.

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
