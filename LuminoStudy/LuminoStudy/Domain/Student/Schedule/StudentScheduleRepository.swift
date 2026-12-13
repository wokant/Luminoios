import Foundation

nonisolated protocol StudentScheduleRepository: Sendable {
    func loadSchedule(context: StudentDashboardContext) async throws -> [StudentDashboardScheduleEntry]
}
