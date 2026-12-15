import Combine
import Foundation

enum TeacherContextSelectionState: Equatable {
    case loading
    case content([TeacherAssignment], selectedID: String?)
    case empty
    case connectionRequired
    case error
}

@MainActor
final class TeacherContextSelectionViewModel: ObservableObject {
    @Published private(set) var state: TeacherContextSelectionState = .loading

    private let repository: any TeacherContextRepository
    private var loadTask: Task<Void, Never>?
    private var generation = UUID()
    private var activeProfileID: String?
    private var activeSchoolID: String?
    private var activeContextGeneration: UUID?

    init(repository: any TeacherContextRepository) {
        self.repository = repository
    }

    func load(profileID: String, schoolID: String, contextGeneration: UUID) {
        clear()
        guard !profileID.isEmpty, !schoolID.isEmpty else {
            state = .error
            return
        }
        activeProfileID = profileID
        activeSchoolID = schoolID
        activeContextGeneration = contextGeneration
        let requestGeneration = generation
        loadTask = Task { [weak self, repository] in
            do {
                let assignments = try await repository.load(schoolID: schoolID)
                guard !Task.isCancelled, let self, self.generation == requestGeneration else { return }
                self.state = assignments.isEmpty ? .empty : .content(assignments, selectedID: nil)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self, self.generation == requestGeneration else { return }
                switch error {
                case AuthenticationError.networkUnavailable, AuthenticationError.timedOut,
                     HTTPClientError.networkUnavailable, HTTPClientError.timedOut:
                    self.state = .connectionRequired
                default:
                    self.state = .error
                }
            }
        }
    }

    func visibleState(profileID: String?, schoolID: String?, contextGeneration: UUID) -> TeacherContextSelectionState {
        guard let profileID, let schoolID,
              activeProfileID == profileID, activeSchoolID == schoolID,
              activeContextGeneration == contextGeneration else { return .loading }
        return state
    }

    func select(_ id: String) {
        guard case let .content(assignments, _) = state,
              assignments.contains(where: { $0.id == id }) else { return }
        state = .content(assignments, selectedID: id)
    }

    func clearSelection() {
        guard case let .content(assignments, _) = state else { return }
        state = .content(assignments, selectedID: nil)
    }

    func clear() {
        generation = UUID()
        activeProfileID = nil
        activeSchoolID = nil
        activeContextGeneration = nil
        loadTask?.cancel()
        loadTask = nil
        state = .loading
    }
}
