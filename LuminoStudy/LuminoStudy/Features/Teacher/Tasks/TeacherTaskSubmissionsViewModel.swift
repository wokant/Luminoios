import Combine
import Foundation

enum TeacherTaskSubmissionsState: Equatable {
    case loading, content([TeacherTaskSubmission]), connectionRequired, error
}

@MainActor
final class TeacherTaskSubmissionsViewModel: ObservableObject {
    @Published private(set) var state: TeacherTaskSubmissionsState = .loading
    private let repository: any TeacherTasksRepository
    private var scope: TeacherTasksScope?
    private var taskID: String?
    private var revision = UUID()
    private var operation: Task<Void, Never>?

    init(repository: any TeacherTasksRepository) { self.repository = repository }

    func visibleState(scope: TeacherTasksScope, taskID: String) -> TeacherTaskSubmissionsState {
        self.scope == scope && self.taskID == taskID ? state : .loading
    }

    func load(_ scope: TeacherTasksScope, taskID: String) {
        clear()
        self.scope = scope
        self.taskID = taskID
        let revision = revision
        operation = Task { [weak self, repository] in
            do {
                let rows = try await repository.submissions(schoolID: scope.schoolID, assignmentID: scope.assignmentID, taskID: taskID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .content(rows)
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
        revision = UUID()
        operation?.cancel()
        operation = nil
        scope = nil
        taskID = nil
        state = .loading
    }
}
