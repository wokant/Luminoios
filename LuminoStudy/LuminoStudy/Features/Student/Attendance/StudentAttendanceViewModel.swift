import Combine
import Foundation

nonisolated enum StudentAttendanceViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentAttendance)
    case empty(StudentAttendance)
    case failure(StudentDashboardFailure)
}

@MainActor
final class StudentAttendanceViewModel: ObservableObject {
    @Published private(set) var state: StudentAttendanceViewState = .idle

    private let loadAttendance: LoadStudentAttendance
    private let failureHandler: StudentAcademicFailureHandler
    private var generation: UInt64 = 0
    private var requestKey: StudentAcademicLoadKey?
    private var requestTask: Task<StudentAttendance, Error>?

    init(repository: any StudentDashboardRepository, failureHandler: StudentAcademicFailureHandler) {
        loadAttendance = LoadStudentAttendance(repository: repository)
        self.failureHandler = failureHandler
    }

    func clear() {
        requestTask?.cancel()
        requestTask = nil
        requestKey = nil
        generation &+= 1
        state = .idle
    }

    func load(context: StudentDashboardContext, filters: StudentAttendanceFilters = StudentAttendanceFilters()) async {
        let key = StudentAcademicLoadKey(context: context, academicPeriodId: nil, attendanceFilters: filters)
        if requestKey == key, let activeRequest = requestTask {
            _ = try? await activeRequest.value
            return
        }
        requestTask?.cancel()
        generation &+= 1
        let requestGeneration = generation
        state = .loading
        let request = Task { try await loadAttendance(context: context, filters: filters) }
        requestTask = request
        requestKey = key
        defer {
            if generation == requestGeneration {
                requestTask = nil
                requestKey = nil
            }
        }
        do {
            let attendance = try await request.value
            try Task.checkCancellation()
            guard generation == requestGeneration else { return }
            state = attendance.items.isEmpty ? .empty(attendance) : .success(attendance)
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
