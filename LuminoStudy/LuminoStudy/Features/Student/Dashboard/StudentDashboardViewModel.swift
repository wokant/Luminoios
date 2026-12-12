import Combine
import Foundation

nonisolated enum StudentDashboardViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentDashboard)
    case empty(StudentDashboard)
    case failure(StudentDashboardFailure)
}

@MainActor
final class StudentDashboardFeatureViewModel: ObservableObject {
    @Published private(set) var state: StudentDashboardViewState = .idle

    private let loadDashboard: LoadStudentDashboard
    private let failureHandler: StudentAcademicFailureHandler
    private var generation: UInt64 = 0
    private var requestTask: Task<StudentDashboard, Error>?

    init(repository: any StudentDashboardRepository, failureHandler: StudentAcademicFailureHandler) {
        loadDashboard = LoadStudentDashboard(repository: repository)
        self.failureHandler = failureHandler
    }

    func clear() {
        requestTask?.cancel()
        requestTask = nil
        generation &+= 1
        state = .idle
    }

    func showSecureStorageFailure() {
        state = .failure(.secureStorage)
    }

    func load(context: StudentDashboardContext) async {
#if DEBUG
        await StudentDashboardRefreshTestMarker.recordIfEnabled(stage: "view-model")
#endif
        requestTask?.cancel()
        generation &+= 1
        let requestGeneration = generation
        state = .loading
        let request = Task { try await loadDashboard(context: context) }
        requestTask = request
        defer {
            if generation == requestGeneration { requestTask = nil }
        }
        do {
            let dashboard = try await request.value
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            state = dashboard.isPartialOfflineSnapshot || !dashboard.enrollments.isEmpty
                ? .success(dashboard)
                : .empty(dashboard)
        } catch let failure as StudentDashboardFailure {
            guard generation == requestGeneration else { return }
            if failureHandler.handle(failure) { return }
            state = .failure(failure)
        } catch is CancellationError {
            guard generation == requestGeneration else { return }
            state = .idle
        } catch {
            guard generation == requestGeneration else { return }
            state = .failure(.unexpected)
        }
    }
}
