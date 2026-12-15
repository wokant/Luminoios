import Combine
import Foundation

enum TeacherAcademicPage: String, Hashable {
    case students
    case schedule
}

enum TeacherAcademicState: Equatable {
    case loading
    case students([TeacherStudent])
    case schedule([TeacherScheduleEntry])
    case connectionRequired
    case error
}

struct TeacherAcademicScope: Equatable {
    let profileID: String
    let schoolID: String
    let assignmentID: String
    let generation: UUID
    let page: TeacherAcademicPage
}

@MainActor
final class TeacherStudentsScheduleViewModel: ObservableObject {
    @Published private(set) var state: TeacherAcademicState = .loading
    private let repository: any TeacherStudentsScheduleRepository
    private var scope: TeacherAcademicScope?
    private var request: Task<Void, Never>?
    private var revision = UUID()

    init(repository: any TeacherStudentsScheduleRepository) { self.repository = repository }

    func load(scope: TeacherAcademicScope, assignment: TeacherAssignment) {
        clear()
        guard !scope.profileID.isEmpty, !scope.schoolID.isEmpty, scope.assignmentID == assignment.id else {
            state = .error
            return
        }
        self.scope = scope
        let current = revision
        request = Task { [weak self, repository] in
            do {
                let result: TeacherAcademicState
                switch scope.page {
                case .students:
                    result = .students(try await repository.students(schoolID: scope.schoolID, assignmentID: assignment.id))
                case .schedule:
                    result = .schedule(try await repository.schedule(schoolID: scope.schoolID, assignment: assignment))
                }
                guard !Task.isCancelled, let self, self.revision == current else { return }
                self.state = result
            } catch {
                guard !Task.isCancelled, let self, self.revision == current else { return }
                switch error {
                case HTTPClientError.networkUnavailable, HTTPClientError.timedOut: self.state = .connectionRequired
                default: self.state = .error
                }
            }
        }
    }

    func visibleState(for scope: TeacherAcademicScope) -> TeacherAcademicState {
        self.scope == scope ? state : .loading
    }

    func clear() {
        revision = UUID()
        request?.cancel()
        request = nil
        scope = nil
        state = .loading
    }
}
