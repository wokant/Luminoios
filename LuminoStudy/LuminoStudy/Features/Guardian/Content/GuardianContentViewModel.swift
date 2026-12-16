import Combine
import Foundation

enum GuardianContentState: Equatable {
    case idle, loading, content(GuardianContentPayload), empty, connectionRequired, error
}

@MainActor
class GuardianContentViewModel: ObservableObject {
    @Published private(set) var state: GuardianContentState = .idle
    let feature: GuardianContentFeature
    private let repository: any GuardianContentRepository
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var scope: Scope?

    init(feature: GuardianContentFeature, repository: any GuardianContentRepository) {
        self.feature = feature
        self.repository = repository
    }

    func load(userID: String, schoolID: String, studentID: String, yearID: String) {
        clear()
        guard !userID.isEmpty, !schoolID.isEmpty, !studentID.isEmpty, !yearID.isEmpty else {
            state = .error
            return
        }
        let current = Scope(user: userID, school: schoolID, student: studentID, year: yearID)
        scope = current
        let request = generation
        state = .loading
        task = Task { [weak self, repository, feature] in
            do {
                let result = try await repository.loadContent(feature: feature, schoolID: schoolID, studentID: studentID, academicYearID: yearID)
                guard !Task.isCancelled, let self, generation == request, scope == current else { return }
                guard result.scope.0 == studentID, result.scope.1 == yearID, result.matches(feature) else {
                    state = .error
                    return
                }
                state = result.isEmpty ? .empty : .content(result)
            } catch is CancellationError { return }
            catch let error as HTTPClientError {
                guard let self, generation == request else { return }
                switch error {
                case .networkUnavailable, .timedOut: state = .connectionRequired
                default: state = .error
                }
            } catch let error as AuthenticationError {
                guard let self, generation == request else { return }
                state = error == .networkUnavailable || error == .timedOut ? .connectionRequired : .error
            } catch {
                guard let self, generation == request else { return }
                state = .error
            }
        }
    }

    func visibleState(userID: String, schoolID: String, studentID: String, yearID: String) -> GuardianContentState {
        scope == Scope(user: userID, school: schoolID, student: studentID, year: yearID) ? state : .idle
    }

    func taskResult(userID: String, schoolID: String, studentID: String, yearID: String, taskID: String) async throws -> GuardianTaskResult {
        let current = Scope(user: userID, school: schoolID, student: studentID, year: yearID)
        let request = generation
        guard feature == .tasks, scope == current else { throw CancellationError() }
        let result = try await repository.loadTaskResult(schoolID: schoolID, studentID: studentID, yearID: yearID, taskID: taskID)
        guard !Task.isCancelled, generation == request, scope == current, result.id == taskID else { throw CancellationError() }
        return result
    }

    func clear() {
        generation = UUID()
        task?.cancel()
        task = nil
        scope = nil
        state = .idle
    }

    private struct Scope: Equatable {
        let user, school, student, year: String
    }
}

private extension GuardianContentPayload {
    var isEmpty: Bool {
        switch self {
        case let .tasks(value): value.items.isEmpty
        case let .news(value): value.items.isEmpty
        case let .events(value): value.items.isEmpty
        }
    }
    func matches(_ feature: GuardianContentFeature) -> Bool {
        switch (self, feature) {
        case (.tasks(_), .tasks), (.news(_), .news), (.events(_), .events): true
        default: false
        }
    }
}

@MainActor final class GuardianTasksViewModel: GuardianContentViewModel {
    init(repository: any GuardianContentRepository) { super.init(feature: .tasks, repository: repository) }
}
@MainActor final class GuardianNewsViewModel: GuardianContentViewModel {
    init(repository: any GuardianContentRepository) { super.init(feature: .news, repository: repository) }
}
@MainActor final class GuardianEventsViewModel: GuardianContentViewModel {
    init(repository: any GuardianContentRepository) { super.init(feature: .events, repository: repository) }
}
