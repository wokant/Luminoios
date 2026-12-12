import Combine
import Foundation

nonisolated enum StudentGradesViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentGrades)
    case empty(StudentGrades)
    case failure(StudentDashboardFailure)
}

@MainActor
final class StudentGradesViewModel: ObservableObject {
    @Published private(set) var state: StudentGradesViewState = .idle

    private let loadGrades: LoadStudentGrades
    private let failureHandler: StudentAcademicFailureHandler
    private var generation: UInt64 = 0
    private var requestKey: StudentAcademicLoadKey?
    private var requestTask: Task<StudentGrades, Error>?

    init(repository: any StudentDashboardRepository, failureHandler: StudentAcademicFailureHandler) {
        loadGrades = LoadStudentGrades(repository: repository)
        self.failureHandler = failureHandler
    }

    func clear() {
        requestTask?.cancel()
        requestTask = nil
        requestKey = nil
        generation &+= 1
        state = .idle
    }

    func load(context: StudentDashboardContext, academicPeriodId: String? = nil) async {
        let key = StudentAcademicLoadKey(context: context, academicPeriodId: academicPeriodId, attendanceFilters: nil)
        if requestKey == key, let activeRequest = requestTask {
            _ = try? await activeRequest.value
            return
        }
        requestTask?.cancel()
        generation &+= 1
        let requestGeneration = generation
        state = .loading
        let request = Task { try await loadGrades(context: context, academicPeriodId: academicPeriodId) }
        requestTask = request
        requestKey = key
        defer {
            if generation == requestGeneration {
                requestTask = nil
                requestKey = nil
            }
        }
        do {
            let grades = try await request.value
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            state = grades.items.isEmpty ? .empty(grades) : .success(grades)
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
