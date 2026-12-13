import Foundation

nonisolated protocol StudentAttendanceRepository: Sendable {
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters) async throws -> StudentAttendance
}
