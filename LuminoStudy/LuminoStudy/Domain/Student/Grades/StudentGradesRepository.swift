import Foundation

nonisolated protocol StudentGradesRepository: Sendable {
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String?) async throws -> StudentGrades
}
