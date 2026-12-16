import Combine
import Foundation

struct TeacherTasksScope: Equatable {
    let profileID: String
    let schoolID: String
    let assignmentID: String
    let generation: UUID
}

enum TeacherTasksState: Equatable {
    case loading, list([TeacherTask]), detail(TeacherTask), connectionRequired, error
}

@MainActor
final class TeacherTasksViewModel: ObservableObject {
    @Published private(set) var state: TeacherTasksState = .loading
    private let repository: any TeacherTasksRepository
    private var scope: TeacherTasksScope?
    private var revision = UUID()
    private var task: Task<Void, Never>?

    let grading: TeacherTaskGradeViewModel
    let submissions: TeacherTaskSubmissionsViewModel
    let authoring: TeacherTaskAuthoringViewModel
    init(repository: any TeacherTasksRepository) {
        self.repository = repository
        self.grading = TeacherTaskGradeViewModel(repository: repository)
        self.submissions = TeacherTaskSubmissionsViewModel(repository: repository)
        self.authoring = TeacherTaskAuthoringViewModel(repository: repository)
    }
    func visibleState(for scope: TeacherTasksScope) -> TeacherTasksState { self.scope == scope ? state : .loading }

    func load(_ scope: TeacherTasksScope, taskID: String? = nil) {
        clear()
        self.scope = scope
        let revision = revision
        task = Task { [weak self, repository] in
            do {
                let result: TeacherTasksState
                if let taskID {
                    result = .detail(try await repository.detail(schoolID: scope.schoolID, assignmentID: scope.assignmentID, taskID: taskID))
                } else {
                    result = .list(try await repository.list(schoolID: scope.schoolID, assignmentID: scope.assignmentID))
                }
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = result
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                switch error {
                case HTTPClientError.networkUnavailable, HTTPClientError.timedOut,
                     AuthenticationError.networkUnavailable, AuthenticationError.timedOut: self.state = .connectionRequired
                default: self.state = .error
                }
            }
        }
    }
    func clear() {
        grading.clear()
        submissions.clear()
        authoring.clear()
        revision = UUID()
        task?.cancel()
        task = nil
        scope = nil
        state = .loading
    }
}
