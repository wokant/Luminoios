import Combine
import Foundation

enum GuardianDashboardState: Equatable {
    case idle
    case loading
    case content(GuardianMobileDashboard)
    case empty(GuardianMobileDashboard)
    case connectionRequired
    case error
}

@MainActor
final class GuardianDashboardViewModel: ObservableObject {
    @Published private(set) var state: GuardianDashboardState = .idle

    private let repository: any GuardianDashboardRepository
    private var requestTask: Task<Void, Never>?
    private var generation = UUID()
    private var activeProfileID: String?
    private var activeSchoolID: String?
    private var activeStudentID: String?

    var currentAcademicYearID: String? {
        switch state {
        case let .content(dashboard), let .empty(dashboard): dashboard.enrollment?.academicYear.id
        default: nil
        }
    }

    init(repository: any GuardianDashboardRepository) {
        self.repository = repository
    }

    func load(profileID: String, schoolID: String, studentID: String) {
        clear()
        activeProfileID = profileID
        activeSchoolID = schoolID
        activeStudentID = studentID
        let requestGeneration = generation
        state = .loading
        requestTask = Task { [weak self, repository] in
            do {
                let dashboard = try await repository.load(schoolID: schoolID, studentID: studentID)
                guard !Task.isCancelled, let self,
                      self.isCurrent(profileID: profileID, schoolID: schoolID, studentID: studentID, generation: requestGeneration) else { return }
                guard dashboard.student.studentID == studentID else {
                    self.state = .error
                    return
                }
                self.state = dashboard.enrollment == nil ? .empty(dashboard) : .content(dashboard)
            } catch is CancellationError {
                return
            } catch let error as AuthenticationError {
                guard let self, self.isCurrent(profileID: profileID, schoolID: schoolID, studentID: studentID, generation: requestGeneration) else { return }
                self.state = error == .networkUnavailable || error == .timedOut ? .connectionRequired : .error
            } catch let error as HTTPClientError {
                guard let self, self.isCurrent(profileID: profileID, schoolID: schoolID, studentID: studentID, generation: requestGeneration) else { return }
                switch error {
                case .networkUnavailable, .timedOut: self.state = .connectionRequired
                default: self.state = .error
                }
            } catch {
                guard let self, self.isCurrent(profileID: profileID, schoolID: schoolID, studentID: studentID, generation: requestGeneration) else { return }
                self.state = .error
            }
        }
    }

    func visibleState(profileID: String?, schoolID: String?, studentID: String?) -> GuardianDashboardState {
        guard let profileID, let schoolID, let studentID,
              activeProfileID == profileID,
              activeSchoolID == schoolID,
              activeStudentID == studentID else { return .idle }
        return state
    }

    func clear() {
        generation = UUID()
        requestTask?.cancel()
        requestTask = nil
        activeProfileID = nil
        activeSchoolID = nil
        activeStudentID = nil
        state = .idle
    }

    private func isCurrent(profileID: String, schoolID: String, studentID: String, generation requestGeneration: UUID) -> Bool {
        generation == requestGeneration && activeProfileID == profileID && activeSchoolID == schoolID && activeStudentID == studentID
    }
}
