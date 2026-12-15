import Combine
import Foundation

enum GuardianProgressState: Equatable {
    case idle, loading, content(GuardianProgressPayload), empty(GuardianProgressPayload), connectionRequired, error
}

@MainActor
class GuardianProgressViewModel: ObservableObject {
    @Published private(set) var state: GuardianProgressState = .idle
    let feature: GuardianProgressFeature
    private let repository: any GuardianProgressRepository
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var scope: Scope?

    init(feature: GuardianProgressFeature, repository: any GuardianProgressRepository) {
        self.feature = feature
        self.repository = repository
    }

    func load(userID: String, schoolID: String, studentID: String, yearID: String, periodID: String? = nil) {
        clear()
        guard !userID.isEmpty, !schoolID.isEmpty, !studentID.isEmpty, !yearID.isEmpty else {
            state = .error
            return
        }
        let current = Scope(user: userID, school: schoolID, student: studentID, year: yearID, period: periodID)
        scope = current
        let request = generation
        state = .loading
        task = Task { [weak self, repository, feature] in
            do {
                let result = try await repository.loadProgress(feature: feature, schoolID: schoolID, studentID: studentID, academicYearID: yearID, periodID: periodID)
                guard !Task.isCancelled, let self, generation == request, scope == current else { return }
                guard result.scope.0 == studentID, result.scope.1 == yearID, result.matches(feature: feature, periodID: periodID) else {
                    state = .error
                    return
                }
                state = result.isEmpty ? .empty(result) : .content(result)
            } catch is CancellationError { return }
            catch let error as AuthenticationError {
                guard let self, generation == request else { return }
                state = error == .networkUnavailable || error == .timedOut ? .connectionRequired : .error
            } catch let error as HTTPClientError {
                guard let self, generation == request else { return }
                switch error {
                case .networkUnavailable, .timedOut: state = .connectionRequired
                default: state = .error
                }
            } catch {
                guard let self, generation == request else { return }
                state = .error
            }
        }
    }

    func visibleState(userID: String, schoolID: String, studentID: String, yearID: String, periodID: String? = nil) -> GuardianProgressState {
        scope == Scope(user: userID, school: schoolID, student: studentID, year: yearID, period: periodID) ? state : .idle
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
        let period: String?
    }
}

private extension GuardianProgressPayload {
    var isEmpty: Bool {
        switch self {
        case let .grades(value): value.periods.isEmpty && value.items.isEmpty && value.summary.isEmpty
        case let .attendance(value): value.periods.isEmpty && value.items.isEmpty && value.summary.allSatisfy { $0.count == 0 }
        case let .progress(value): value.grades.isEmpty && value.attendance.allSatisfy { $0.count == 0 } && value.tasks.total == 0
        }
    }

    func matches(feature: GuardianProgressFeature, periodID: String?) -> Bool {
        switch (self, feature) {
        case let (.grades(value), .grades):
            guard periodID == nil || value.periods.contains(where: { $0.id == periodID }) else { return false }
            return value.items.allSatisfy { item in value.periods.contains { $0.id == item.periodId } && (periodID == nil || item.periodId == periodID) }
        case let (.attendance(value), .attendance):
            return periodID == nil || value.periods.contains(where: { $0.id == periodID })
        case (.progress(_), .progress): return true
        default: return false
        }
    }
}

@MainActor
final class GuardianGradesViewModel: GuardianProgressViewModel {
    init(repository: any GuardianProgressRepository) { super.init(feature: .grades, repository: repository) }
}

@MainActor
final class GuardianAttendanceViewModel: GuardianProgressViewModel {
    init(repository: any GuardianProgressRepository) { super.init(feature: .attendance, repository: repository) }
}

@MainActor
final class GuardianOverviewViewModel: GuardianProgressViewModel {
    init(repository: any GuardianProgressRepository) { super.init(feature: .progress, repository: repository) }
}
