import Combine
import Foundation

enum GuardianSubjectDetailState: Equatable {
    case idle, loading, content(GuardianAcademicSubjectDetail), emptySchedule(GuardianAcademicSubjectDetail), connectionRequired, error
}

@MainActor
final class GuardianSubjectDetailViewModel: ObservableObject {
    @Published private(set) var state: GuardianSubjectDetailState = .idle
    private let repository: any GuardianSubjectDetailRepository
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var scope: Scope?

    init(repository: any GuardianSubjectDetailRepository) { self.repository = repository }

    func load(userID: String, schoolID: String, studentID: String, assignmentID: String, academicYearID: String) {
        clear()
        let current = Scope(userID: userID, schoolID: schoolID, studentID: studentID, assignmentID: assignmentID, academicYearID: academicYearID)
        scope = current
        let request = generation
        state = .loading
        task = Task { [weak self, repository] in
            do {
                let detail = try await repository.loadSubjectDetail(
                    schoolID: schoolID, studentID: studentID, assignmentID: assignmentID, academicYearID: academicYearID
                )
                guard !Task.isCancelled, let self, self.generation == request, self.scope == current,
                      detail.studentID == studentID, detail.academicYearID == academicYearID, detail.assignmentID == assignmentID else { return }
                state = detail.schedule.isEmpty ? .emptySchedule(detail) : .content(detail)
            } catch is CancellationError { return }
            catch let error as AuthenticationError {
                guard let self, self.generation == request else { return }
                state = error == .networkUnavailable || error == .timedOut ? .connectionRequired : .error
            } catch let error as HTTPClientError {
                guard let self, self.generation == request else { return }
                switch error {
                case .networkUnavailable, .timedOut: state = .connectionRequired
                default: state = .error
                }
            } catch {
                guard let self, self.generation == request else { return }
                state = .error
            }
        }
    }

    func visibleState(userID: String?, schoolID: String?, studentID: String?, assignmentID: String?, academicYearID: String?) -> GuardianSubjectDetailState {
        guard let userID, let schoolID, let studentID, let assignmentID, let academicYearID,
              scope == Scope(userID: userID, schoolID: schoolID, studentID: studentID, assignmentID: assignmentID, academicYearID: academicYearID) else {
            return .idle
        }
        return state
    }

    func clear() {
        generation = UUID()
        task?.cancel()
        task = nil
        scope = nil
        state = .idle
    }

    private struct Scope: Equatable {
        let userID: String
        let schoolID: String
        let studentID: String
        let assignmentID: String
        let academicYearID: String
    }
}
