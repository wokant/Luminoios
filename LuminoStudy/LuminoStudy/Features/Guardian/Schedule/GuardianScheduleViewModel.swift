import Combine
import Foundation

enum GuardianScheduleState: Equatable {
    case idle, loading, content([GuardianAcademicScheduleItem]), empty, connectionRequired, error
}

@MainActor
final class GuardianScheduleViewModel: ObservableObject {
    @Published private(set) var state: GuardianScheduleState = .idle
    private let repository: any GuardianScheduleRepository
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var scope: (user: String, school: String, student: String, year: String)?

    init(repository: any GuardianScheduleRepository) { self.repository = repository }

    func load(userID: String, schoolID: String, studentID: String, academicYearID: String) {
        clear()
        scope = (userID, schoolID, studentID, academicYearID)
        let request = generation
        state = .loading
        task = Task { [weak self, repository] in
            do {
                let result = try await repository.loadSchedule(schoolID: schoolID, studentID: studentID, academicYearID: academicYearID)
                guard !Task.isCancelled, let self, self.generation == request,
                      self.scope?.user == userID, self.scope?.school == schoolID,
                      self.scope?.student == studentID, self.scope?.year == academicYearID else { return }
                guard result.studentID == studentID, result.academicYearID == academicYearID else {
                    state = .error
                    return
                }
                state = result.items.isEmpty ? .empty : .content(result.items)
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

    func visibleState(userID: String?, schoolID: String?, studentID: String?, academicYearID: String?) -> GuardianScheduleState {
        guard let userID, let schoolID, let studentID, let academicYearID,
              scope?.user == userID, scope?.school == schoolID,
              scope?.student == studentID, scope?.year == academicYearID else { return .idle }
        return state
    }

    func clear() {
        generation = UUID()
        task?.cancel()
        task = nil
        scope = nil
        state = .idle
    }
}
