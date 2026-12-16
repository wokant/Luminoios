import Combine
import Foundation

struct StudentTasksScope: Equatable {
    let profileID: String
    let schoolID: String
    let generation: UUID
}

enum StudentTasksState: Equatable {
    case loading, empty, list([StudentTaskSummary]), connectionRequired, error
}

enum StudentTaskDetailState: Equatable {
    case loading, content(StudentTaskDetail), connectionRequired, error
}

@MainActor
final class StudentTasksViewModel: ObservableObject {
    @Published private(set) var state: StudentTasksState = .loading
    @Published private(set) var years: [StudentTaskYear] = []
    @Published private(set) var selectedYear: String?
    @Published private(set) var detailState: StudentTaskDetailState = .loading
    private var detailRequest: Task<Void, Never>?
    private var detailRevision = UUID()
    private var detailID: String?
    private let repository: any StudentTasksRepository
    private var scope: StudentTasksScope?
    private var revision = UUID()
    private var request: Task<Void, Never>?

    init(repository: any StudentTasksRepository) { self.repository = repository }

    func visibleState(for scope: StudentTasksScope) -> StudentTasksState { self.scope == scope ? state : .loading }
    func visibleYears(for scope: StudentTasksScope) -> [StudentTaskYear] { self.scope == scope ? years : [] }
    func visibleYear(for scope: StudentTasksScope) -> String? { self.scope == scope ? selectedYear : nil }

    func load(_ scope: StudentTasksScope, online: Bool) {
        clear()
        self.scope = scope
        guard online else { state = .connectionRequired; return }
        let revision = revision
        request = Task { [weak self, repository] in
            do {
                let years = try await repository.years(schoolID: scope.schoolID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.years = years
                let current = years.filter(\.isCurrent)
                let year = current.count == 1 ? current.first : (years.count == 1 ? years.first : nil)
                guard let year else { self.state = .empty; return }
                self.select(year.id, scope: scope)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = Self.failure(error)
            }
        }
    }

    func select(_ yearID: String, scope: StudentTasksScope) {
        guard self.scope == scope, years.contains(where: { $0.id == yearID }) else { return }
        clearDetail()
        request?.cancel()
        revision = UUID()
        let revision = revision
        selectedYear = yearID
        state = .loading
        request = Task { [weak self, repository] in
            do {
                let rows = try await repository.list(schoolID: scope.schoolID, yearID: yearID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = rows.isEmpty ? .empty : .list(rows)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = Self.failure(error)
            }
        }
    }

    func visibleDetail(for scope: StudentTasksScope, taskID: String) -> StudentTaskDetailState {
        self.scope == scope && detailID == taskID ? detailState : .loading
    }

    func loadDetail(_ taskID: String, scope: StudentTasksScope, online: Bool) {
        clearDetail()
        guard self.scope == scope, let year = selectedYear,
              case let .list(rows) = state, rows.contains(where: { $0.id == taskID }) else { return }
        detailID = taskID
        guard online else { detailState = .connectionRequired; return }
        let revision = detailRevision
        detailRequest = Task { [weak self, repository] in
            do {
                let detail = try await repository.detail(schoolID: scope.schoolID, yearID: year, taskID: taskID)
                guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
                self.detailState = .content(detail)
            } catch {
                guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
                self.detailState = Self.failure(error) == .connectionRequired ? .connectionRequired : .error
            }
        }
    }

    func clearDetail() {
        detailRevision = UUID()
        detailRequest?.cancel()
        detailRequest = nil
        detailID = nil
        detailState = .loading
    }

    func clear() {
        clearDetail()
        revision = UUID()
        request?.cancel()
        request = nil
        scope = nil
        years = []
        selectedYear = nil
        state = .loading
    }

    private static func failure(_ error: Error) -> StudentTasksState {
        switch error {
        case HTTPClientError.networkUnavailable, HTTPClientError.timedOut,
             AuthenticationError.networkUnavailable, AuthenticationError.timedOut: return .connectionRequired
        default: return .error
        }
    }
}
