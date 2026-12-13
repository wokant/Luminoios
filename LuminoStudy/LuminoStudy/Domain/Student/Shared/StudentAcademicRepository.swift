import Foundation

/// Composition contract used only by app wiring and integration fixtures.
/// Feature ViewModels depend on their own narrow repository protocols.
nonisolated protocol StudentDashboardRepository: Sendable,
    StudentDashboardReadingRepository,
    StudentSubjectsRepository,
    StudentScheduleRepository,
    StudentGradesRepository,
    StudentAttendanceRepository {}
