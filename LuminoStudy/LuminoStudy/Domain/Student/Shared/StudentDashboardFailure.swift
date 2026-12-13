import Foundation

nonisolated enum StudentDashboardEmptyReason: Equatable, Sendable {
    case noEnrollment
}

nonisolated enum StudentDashboardFailure: Error, Equatable, Sendable {
    case networkUnavailable
    case unauthorized
    case institutionAccessDenied
    case invalidAcademicYear
    case server
    case rateLimited
    case secureStorage
    case unexpected
}
