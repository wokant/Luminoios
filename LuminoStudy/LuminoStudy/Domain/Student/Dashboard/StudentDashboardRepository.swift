import Foundation

nonisolated protocol StudentDashboardReadingRepository: Sendable {
    func load(context: StudentDashboardContext) async throws -> StudentDashboard
}
