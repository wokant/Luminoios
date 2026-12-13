import Combine
import Foundation

nonisolated enum StudentScheduleViewState: Equatable, Sendable {
    case idle
    case loading
    case success([StudentDashboardScheduleEntry])
    case empty
    case failure(StudentDashboardFailure)
}

@MainActor
final class StudentScheduleViewModel: ObservableObject {
    @Published private(set) var state: StudentScheduleViewState = .idle

    private let repository: any StudentScheduleRepository
    private let failureHandler: StudentAcademicFailureHandler
    private var generation: UInt64 = 0
    private var requestKey: StudentAcademicLoadKey?
    private var requestTask: Task<[StudentDashboardScheduleEntry], Error>?

    init(repository: any StudentScheduleRepository, failureHandler: StudentAcademicFailureHandler) {
        self.repository = repository
        self.failureHandler = failureHandler
    }

    func clear() {
        requestTask?.cancel()
        requestTask = nil
        requestKey = nil
        generation &+= 1
        state = .idle
    }

    func load(context: StudentDashboardContext) async {
        let key = StudentAcademicLoadKey(context: context, academicPeriodId: nil, attendanceFilters: nil)
        if requestKey == key, let activeRequest = requestTask {
            _ = try? await activeRequest.value
            return
        }
        requestTask?.cancel()
        generation &+= 1
        let requestGeneration = generation
        state = .loading
        let request = Task { try await repository.loadSchedule(context: context) }
        requestTask = request
        requestKey = key
        defer {
            if generation == requestGeneration {
                requestTask = nil
                requestKey = nil
            }
        }
        do {
            let entries = try await request.value
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            state = entries.isEmpty ? .empty : .success(entries)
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
