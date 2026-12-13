import Foundation

nonisolated struct StudentAcademicPeriod: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let startsOn: String
    let endsOn: String
    let isClosed: Bool
}

nonisolated struct StudentDashboardContext: Equatable, Sendable {
    let schoolId: String
    let academicYearId: String?
    /// A persisted UI selection used only to equality-check signed offline claims.
    /// It is never used to derive user, student, role, or institution authority.
    let offlineSelectionHint: PortalContext?

    init(
        schoolId: String,
        academicYearId: String? = nil,
        offlineSelectionHint: PortalContext? = nil
    ) {
        self.schoolId = schoolId
        self.academicYearId = academicYearId
        self.offlineSelectionHint = offlineSelectionHint
    }
}
