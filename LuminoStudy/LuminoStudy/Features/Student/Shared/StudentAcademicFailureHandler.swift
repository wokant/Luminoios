import Foundation

@MainActor
final class StudentAcademicFailureHandler {
    var onSessionExpired: (@MainActor () -> Void)?
    var onSecureStorageFailure: (@MainActor () -> Void)?

    func handle(_ failure: StudentDashboardFailure) -> Bool {
        switch failure {
        case .unauthorized:
            onSessionExpired?()
            return true
        case .secureStorage:
            onSecureStorageFailure?()
            return true
        default:
            return false
        }
    }
}
