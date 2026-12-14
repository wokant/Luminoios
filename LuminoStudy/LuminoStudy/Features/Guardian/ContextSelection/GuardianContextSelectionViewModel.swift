import Combine
import Foundation

enum GuardianContextSelectionState: Equatable {
    case loading
    case content(GuardianMobileContext, selectedChildID: String?)
    case empty
    case connectionRequired
    case error
}

@MainActor
final class GuardianContextSelectionViewModel: ObservableObject {
    @Published private(set) var state: GuardianContextSelectionState = .loading

    private let repository: any GuardianContextRepository
    private var loadTask: Task<Void, Never>?
    private var generation = UUID()
    private var activeProfileID: String?
    private var activeSchoolID: String?

    init(repository: any GuardianContextRepository) {
        self.repository = repository
    }

    func load(profileID: String, schoolID: String) {
        clear()
        activeProfileID = profileID
        activeSchoolID = schoolID
        let requestProfileID = profileID
        let requestSchoolID = schoolID
        let requestGeneration = generation
        state = .loading
        loadTask = Task { [weak self, repository] in
            do {
                let context = try await repository.load(schoolID: schoolID)
                guard !Task.isCancelled, let self,
                      self.generation == requestGeneration,
                      self.activeProfileID == requestProfileID,
                      self.activeSchoolID == requestSchoolID else { return }
                guard context.institution.id == schoolID else {
                    self.state = .error
                    return
                }
                self.state = context.children.isEmpty ? .empty : .content(context, selectedChildID: nil)
            } catch is CancellationError {
                return
            } catch let error as AuthenticationError {
                guard let self, self.generation == requestGeneration,
                      self.activeProfileID == requestProfileID,
                      self.activeSchoolID == requestSchoolID else { return }
                self.state = error == .networkUnavailable || error == .timedOut ? .connectionRequired : .error
            } catch let error as HTTPClientError {
                guard let self, self.generation == requestGeneration,
                      self.activeProfileID == requestProfileID,
                      self.activeSchoolID == requestSchoolID else { return }
                switch error {
                case .networkUnavailable, .timedOut: self.state = .connectionRequired
                default: self.state = .error
                }
            } catch {
                guard let self, self.generation == requestGeneration,
                      self.activeProfileID == requestProfileID,
                      self.activeSchoolID == requestSchoolID else { return }
                self.state = .error
            }
        }
    }

    func visibleState(for profileID: String?, schoolID: String?) -> GuardianContextSelectionState {
        guard let profileID, let schoolID,
              activeProfileID == profileID,
              activeSchoolID == schoolID else { return .loading }
        return state
    }

    func select(_ child: GuardianChild) {
        guard case let .content(context, _) = state,
              context.children.contains(where: { $0.studentID == child.studentID }) else { return }
        state = .content(context, selectedChildID: child.studentID)
    }

    func clearSelectedChild() {
        guard case let .content(context, _) = state else { return }
        state = .content(context, selectedChildID: nil)
    }

    func clear() {
        generation = UUID()
        activeProfileID = nil
        activeSchoolID = nil
        loadTask?.cancel()
        loadTask = nil
        state = .loading
    }
}
