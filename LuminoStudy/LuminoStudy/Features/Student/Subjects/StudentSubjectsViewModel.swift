import Combine
import Foundation

nonisolated enum StudentSubjectsViewState: Equatable, Sendable {
    case idle
    case loading
    case success([StudentDashboardSubject])
    case empty
    case failure(StudentDashboardFailure)
}

nonisolated enum StudentSubjectDetailViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentSubjectDetail)
    case failure(StudentDashboardFailure)
}

@MainActor
final class StudentSubjectsViewModel: ObservableObject {
    @Published private(set) var state: StudentSubjectsViewState = .idle
    @Published private(set) var detailState: StudentSubjectDetailViewState = .idle

    private let loadSubjects: LoadStudentSubjects
    private let loadSubjectDetail: LoadStudentSubjectDetail
    private let failureHandler: StudentAcademicFailureHandler
    private var generation: UInt64 = 0
    private var detailGeneration: UInt64 = 0
    private var requestKey: StudentAcademicLoadKey?
    private var requestTask: Task<[StudentDashboardSubject], Error>?
    private var detailRequestTask: Task<StudentSubjectDetail, Error>?

    init(repository: any StudentDashboardRepository, failureHandler: StudentAcademicFailureHandler) {
        loadSubjects = LoadStudentSubjects(repository: repository)
        loadSubjectDetail = LoadStudentSubjectDetail(repository: repository)
        self.failureHandler = failureHandler
    }

    func clear() {
        requestTask?.cancel()
        detailRequestTask?.cancel()
        requestTask = nil
        detailRequestTask = nil
        requestKey = nil
        generation &+= 1
        detailGeneration &+= 1
        state = .idle
        detailState = .idle
    }

    func clearDetail() {
        detailRequestTask?.cancel()
        detailRequestTask = nil
        detailGeneration &+= 1
        detailState = .idle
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
        let request = Task { try await loadSubjects(context: context) }
        requestTask = request
        requestKey = key
        defer {
            if generation == requestGeneration {
                requestTask = nil
                requestKey = nil
            }
        }
        var requestReturned = false
        do {
            let subjects = try await request.value
            requestReturned = true
#if DEBUG
            let requestWasCancelled = Task.isCancelled
            let requestGenerationIsCurrent = generation == requestGeneration
            let returnedReceipt = Task.detached(priority: .utility) {
                await UITestOfflinePersistenceDiagnostics.record(
                    event: "subjects_request_returned",
                    fields: [
                        "requestCancelled": requestWasCancelled,
                        "generationCurrent": requestGenerationIsCurrent,
                    ]
                )
            }
            await returnedReceipt.value
#endif
            guard generation == requestGeneration else {
                await recordOutcome(returned: true, cancelled: false, failed: false, current: false, applied: false)
                return
            }
            state = subjects.isEmpty ? .empty : .success(subjects)
            await recordOutcome(returned: true, cancelled: false, failed: false, current: true, applied: true)
        } catch let failure as StudentDashboardFailure {
            guard generation == requestGeneration else {
                await recordOutcome(returned: requestReturned, cancelled: false, failed: true, current: false, applied: false)
                return
            }
            if failureHandler.handle(failure) {
                await recordOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
                return
            }
            state = .failure(failure)
            await recordOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
        } catch is CancellationError {
            guard generation == requestGeneration else {
                await recordOutcome(returned: requestReturned, cancelled: true, failed: false, current: false, applied: false)
                return
            }
            state = .idle
            await recordOutcome(returned: requestReturned, cancelled: true, failed: false, current: true, applied: true)
        } catch {
            guard generation == requestGeneration else {
                await recordOutcome(returned: requestReturned, cancelled: false, failed: true, current: false, applied: false)
                return
            }
            state = .failure(.unexpected)
            await recordOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
        }
    }

    func loadDetail(context: StudentDashboardContext, assignmentId: String) async {
        detailRequestTask?.cancel()
        detailGeneration &+= 1
        let requestGeneration = detailGeneration
        detailState = .loading
        let request = Task { try await loadSubjectDetail(context: context, assignmentId: assignmentId) }
        detailRequestTask = request
        defer {
            if detailGeneration == requestGeneration { detailRequestTask = nil }
        }
        do {
            let detail = try await request.value
            try Task.checkCancellation()
            guard detailGeneration == requestGeneration else { return }
            detailState = .success(detail)
        } catch let failure as StudentDashboardFailure {
            guard detailGeneration == requestGeneration else { return }
            if failureHandler.handle(failure) { return }
            detailState = .failure(failure)
        } catch is CancellationError {
            guard detailGeneration == requestGeneration else { return }
            detailState = .idle
        } catch {
            guard detailGeneration == requestGeneration else { return }
            detailState = .failure(.unexpected)
        }
    }

#if DEBUG
    private func recordOutcome(returned: Bool, cancelled: Bool, failed: Bool, current: Bool, applied: Bool) async {
        let receipt = Task.detached(priority: .utility) {
            await UITestOfflinePersistenceDiagnostics.record(
                event: "subjects_view_model_outcome",
                fields: [
                    "requestReturned": returned,
                    "requestCancelled": cancelled,
                    "requestFailed": failed,
                    "generationCurrent": current,
                    "stateApplied": applied,
                ]
            )
        }
        await receipt.value
    }
#else
    private func recordOutcome(returned: Bool, cancelled: Bool, failed: Bool, current: Bool, applied: Bool) async { }
#endif
}
