import Foundation

nonisolated protocol StudentSubjectsRepository: Sendable {
    func loadSubjects(context: StudentDashboardContext) async throws -> [StudentDashboardSubject]
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async throws -> StudentSubjectDetail
}
