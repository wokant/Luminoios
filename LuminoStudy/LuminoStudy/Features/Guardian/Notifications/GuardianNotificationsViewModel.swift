import Combine
import Foundation

enum GuardianNotificationsState: Equatable {
    case idle, loading, content([GuardianNotification], count: Int, next: String?), connectionRequired, error
}

@MainActor
final class GuardianNotificationsViewModel: ObservableObject {
    @Published private(set) var state: GuardianNotificationsState = .idle
    @Published private(set) var preferences: GuardianPreferences?
    @Published private(set) var preferenceError = false
    @Published private(set) var saving = false
    private let repository: any GuardianNotificationsRepository
    private var scope: Scope?
    private var generation = UUID()
    private var task: Task<Void, Never>?

    init(repository: any GuardianNotificationsRepository) { self.repository = repository }

    func load(userID: String, schoolID: String) {
        clear()
        guard !userID.isEmpty, !schoolID.isEmpty else { state = .error; return }
        let current = Scope(user: userID, school: schoolID)
        scope = current
        let version = generation
        state = .loading
        task = Task { [weak self, repository] in
            do {
                async let page = repository.notifications(schoolID: schoolID, cursor: nil)
                async let count = repository.unreadCount(schoolID: schoolID)
                let (result, unread) = try await (page, count)
                guard let self, !Task.isCancelled, generation == version, scope == current else { return }
                state = .content(result.items, count: unread, next: result.hasNext ? result.nextCursor : nil)
            } catch { self?.fail(error, version: version) }
        }
    }

    func nextPage() {
        guard let scope, case let .content(_, _, next) = state, let next else { return }
        let version = generation
        task?.cancel()
        task = Task { [weak self, repository] in
            do {
                let page = try await repository.notifications(schoolID: scope.school, cursor: next)
                guard let self, !Task.isCancelled, generation == version,
                      case let .content(items, count, _) = state else { return }
                let existing = Set(items.map(\.id))
                state = .content(items + page.items.filter { !existing.contains($0.id) }, count: count, next: page.hasNext ? page.nextCursor : nil)
            } catch { self?.fail(error, version: version) }
        }
    }

    func markRead(_ id: String) {
        guard let scope, case let .content(items, _, _) = state, items.contains(where: { $0.id == id }) else { return }
        let version = generation
        task?.cancel()
        task = Task { [weak self, repository] in
            do {
                _ = try await repository.markRead(schoolID: scope.school, id: id)
                guard let self, !Task.isCancelled, generation == version else { return }
                load(userID: scope.user, schoolID: scope.school)
            } catch { self?.fail(error, version: version) }
        }
    }

    func loadPreferences(userID: String, schoolID: String) {
        clear()
        guard !userID.isEmpty, !schoolID.isEmpty else { preferenceError = true; return }
        let version = generation
        scope = Scope(user: userID, school: schoolID)
        task = Task { [weak self, repository] in
            do {
                let value = try await repository.preferences(schoolID: schoolID)
                guard let self, !Task.isCancelled, generation == version else { return }
                preferences = value
            } catch { if let self, generation == version { preferenceError = true } }
        }
    }

    func savePreferences(_ value: GuardianPreferences) {
        guard let scope, preferences != nil, !saving else { return }
        saving = true
        let version = generation
        task?.cancel()
        task = Task { [weak self, repository] in
            do {
                let saved = try await repository.updatePreferences(schoolID: scope.school, preferences: value)
                guard let self, !Task.isCancelled, generation == version else { return }
                preferences = saved
                preferenceError = false
                saving = false
            } catch { if let self, generation == version { preferenceError = true; saving = false } }
        }
    }

    func matches(userID: String, schoolID: String) -> Bool { scope == Scope(user: userID, school: schoolID) }

    func clear() {
        generation = UUID()
        task?.cancel()
        task = nil
        scope = nil
        state = .idle
        preferences = nil
        preferenceError = false
        saving = false
    }

    private func fail(_ error: any Error, version: UUID) {
        guard generation == version else { return }
        if let error = error as? HTTPClientError {
            switch error {
            case .networkUnavailable, .timedOut: state = .connectionRequired
            default: state = .error
            }
        } else { state = .error }
    }
    private struct Scope: Equatable { let user, school: String }
}
