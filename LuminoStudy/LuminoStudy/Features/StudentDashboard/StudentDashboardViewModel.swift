import Combine
import Foundation

nonisolated enum StudentDashboardViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentDashboard)
    case empty(StudentDashboard)
    case failure(StudentDashboardFailure)
}

nonisolated enum StudentSubjectDetailViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentSubjectDetail)
    case failure(StudentDashboardFailure)
}

nonisolated enum StudentSubjectsViewState: Equatable, Sendable {
    case idle
    case loading
    case success([StudentDashboardSubject])
    case empty
    case failure(StudentDashboardFailure)
}

nonisolated enum StudentScheduleViewState: Equatable, Sendable {
    case idle
    case loading
    case success([StudentDashboardScheduleEntry])
    case empty
    case failure(StudentDashboardFailure)
}

nonisolated enum StudentGradesViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentGrades)
    case empty(StudentGrades)
    case failure(StudentDashboardFailure)
}

nonisolated enum StudentAttendanceViewState: Equatable, Sendable {
    case idle
    case loading
    case success(StudentAttendance)
    case empty(StudentAttendance)
    case failure(StudentDashboardFailure)
}

private struct StudentAcademicLoadKey: Equatable {
    let context: StudentDashboardContext
    let academicPeriodId: String?
    let attendanceFilters: StudentAttendanceFilters?
}

@MainActor
final class StudentDashboardViewModel: ObservableObject {
    @Published private(set) var state: StudentDashboardViewState = .idle
    @Published private(set) var subjectsState: StudentSubjectsViewState = .idle
    @Published private(set) var subjectDetailState: StudentSubjectDetailViewState = .idle
    @Published private(set) var scheduleState: StudentScheduleViewState = .idle
    @Published private(set) var gradesState: StudentGradesViewState = .idle
    @Published private(set) var attendanceState: StudentAttendanceViewState = .idle
    @Published private(set) var sessionExpired = false

    private let loadDashboard: LoadStudentDashboard
    private let executeLoadSubjects: LoadStudentSubjects
    private let executeLoadSubjectDetail: LoadStudentSubjectDetail
    private let executeLoadSchedule: LoadStudentSchedule
    private let executeLoadGrades: LoadStudentGrades
    private let executeLoadAttendance: LoadStudentAttendance
    private var loadGeneration: UInt64 = 0
    private var subjectsGeneration: UInt64 = 0
    private var subjectDetailGeneration: UInt64 = 0
    private var scheduleGeneration: UInt64 = 0
    private var gradesGeneration: UInt64 = 0
    private var attendanceGeneration: UInt64 = 0
    private var subjectsRequestKey: StudentAcademicLoadKey?
    private var scheduleRequestKey: StudentAcademicLoadKey?
    private var gradesRequestKey: StudentAcademicLoadKey?
    private var attendanceRequestKey: StudentAcademicLoadKey?
    private var dashboardRequestTask: Task<StudentDashboard, Error>?
    private var subjectsRequestTask: Task<[StudentDashboardSubject], Error>?
    private var subjectDetailRequestTask: Task<StudentSubjectDetail, Error>?
    private var scheduleRequestTask: Task<[StudentDashboardScheduleEntry], Error>?
    private var gradesRequestTask: Task<StudentGrades, Error>?
    private var attendanceRequestTask: Task<StudentAttendance, Error>?

    init(repository: any StudentDashboardRepository) {
        loadDashboard = LoadStudentDashboard(repository: repository)
        executeLoadSubjects = LoadStudentSubjects(repository: repository)
        executeLoadSubjectDetail = LoadStudentSubjectDetail(repository: repository)
        executeLoadSchedule = LoadStudentSchedule(repository: repository)
        executeLoadGrades = LoadStudentGrades(repository: repository)
        executeLoadAttendance = LoadStudentAttendance(repository: repository)
    }

    func clear() {
        cancelRequests()
        loadGeneration &+= 1
        subjectsGeneration &+= 1
        subjectDetailGeneration &+= 1
        scheduleGeneration &+= 1
        gradesGeneration &+= 1
        attendanceGeneration &+= 1
        state = .idle
        subjectsState = .idle
        subjectDetailState = .idle
        scheduleState = .idle
        gradesState = .idle
        attendanceState = .idle
        sessionExpired = false
    }

    func loadSubjects(context: StudentDashboardContext) async {
        let requestKey = StudentAcademicLoadKey(context: context, academicPeriodId: nil, attendanceFilters: nil)
        if subjectsRequestKey == requestKey, let activeRequest = subjectsRequestTask {
            _ = try? await activeRequest.value
            return
        }
        subjectsRequestTask?.cancel()
        subjectsGeneration &+= 1
        let generation = subjectsGeneration
        subjectsState = .loading
        let request = Task { try await executeLoadSubjects(context: context) }
        subjectsRequestTask = request
        subjectsRequestKey = requestKey
        defer {
            if subjectsGeneration == generation {
                subjectsRequestTask = nil
                subjectsRequestKey = nil
            }
        }
        var requestReturned = false
        do {
            let subjects = try await request.value
            requestReturned = true
#if DEBUG
            let requestWasCancelled = Task.isCancelled
            let requestGenerationIsCurrent = subjectsGeneration == generation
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
            guard subjectsGeneration == generation else {
                await recordSubjectsOutcome(returned: true, cancelled: false, failed: false, current: false, applied: false)
                return
            }
            subjectsState = subjects.isEmpty ? .empty : .success(subjects)
            await recordSubjectsOutcome(returned: true, cancelled: false, failed: false, current: true, applied: true)
        } catch let failure as StudentDashboardFailure {
            guard subjectsGeneration == generation else {
                await recordSubjectsOutcome(returned: requestReturned, cancelled: false, failed: true, current: false, applied: false)
                return
            }
            if failure == .unauthorized {
                expireSession()
                await recordSubjectsOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
                return
            }
            if failure == .secureStorage {
                clearAcademicDataAfterStorageFailure()
                await recordSubjectsOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
                return
            }
            subjectsState = .failure(failure)
            await recordSubjectsOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
        } catch is CancellationError {
            guard subjectsGeneration == generation else {
                await recordSubjectsOutcome(returned: requestReturned, cancelled: true, failed: false, current: false, applied: false)
                return
            }
            subjectsState = .idle
            await recordSubjectsOutcome(returned: requestReturned, cancelled: true, failed: false, current: true, applied: true)
        } catch {
            guard subjectsGeneration == generation else {
                await recordSubjectsOutcome(returned: requestReturned, cancelled: false, failed: true, current: false, applied: false)
                return
            }
            subjectsState = .failure(.unexpected)
            await recordSubjectsOutcome(returned: requestReturned, cancelled: false, failed: true, current: true, applied: true)
        }
    }

#if DEBUG
    private func recordSubjectsOutcome(
        returned: Bool,
        cancelled: Bool,
        failed: Bool,
        current: Bool,
        applied: Bool
    ) async {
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
#endif

    func load(context: StudentDashboardContext) async {
#if DEBUG
        await StudentDashboardRefreshTestMarker.recordIfEnabled(stage: "view-model")
#endif
        dashboardRequestTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        state = .loading
        let request = Task { try await loadDashboard(context: context) }
        dashboardRequestTask = request
        defer { if loadGeneration == generation { dashboardRequestTask = nil } }
        do {
            let dashboard = try await request.value
            try Task.checkCancellation()
            guard loadGeneration == generation else { return }
            state = dashboard.isPartialOfflineSnapshot || !dashboard.enrollments.isEmpty
                ? .success(dashboard)
                : .empty(dashboard)
        } catch let failure as StudentDashboardFailure {
            guard loadGeneration == generation else { return }
            if failure == .unauthorized { expireSession(); return }
            if failure == .secureStorage { clearAcademicDataAfterStorageFailure(); return }
            state = .failure(failure)
        } catch is CancellationError {
            guard loadGeneration == generation else { return }
            state = .idle
        } catch {
            guard loadGeneration == generation else { return }
            state = .failure(.unexpected)
        }
    }

    func loadSchedule(context: StudentDashboardContext) async {
        let requestKey = StudentAcademicLoadKey(context: context, academicPeriodId: nil, attendanceFilters: nil)
        if scheduleRequestKey == requestKey, let activeRequest = scheduleRequestTask {
            _ = try? await activeRequest.value
            return
        }
        scheduleRequestTask?.cancel()
        scheduleGeneration &+= 1
        let generation = scheduleGeneration
        scheduleState = .loading
        let request = Task { try await executeLoadSchedule(context: context) }
        scheduleRequestTask = request
        scheduleRequestKey = requestKey
        defer {
            if scheduleGeneration == generation {
                scheduleRequestTask = nil
                scheduleRequestKey = nil
            }
        }
        do {
            let entries = try await request.value
            try Task.checkCancellation()
            guard scheduleGeneration == generation else { return }
            scheduleState = entries.isEmpty ? .empty : .success(entries)
        } catch let failure as StudentDashboardFailure {
            guard scheduleGeneration == generation else { return }
            if failure == .unauthorized { expireSession(); return }
            if failure == .secureStorage { clearAcademicDataAfterStorageFailure(); return }
            scheduleState = .failure(failure)
        } catch is CancellationError {
            guard scheduleGeneration == generation else { return }
            scheduleState = .idle
        } catch {
            guard scheduleGeneration == generation else { return }
            scheduleState = .failure(.unexpected)
        }
    }

    func loadGrades(context: StudentDashboardContext, academicPeriodId: String? = nil) async {
        let requestKey = StudentAcademicLoadKey(context: context, academicPeriodId: academicPeriodId, attendanceFilters: nil)
        if gradesRequestKey == requestKey, let activeRequest = gradesRequestTask {
            _ = try? await activeRequest.value
            return
        }
        gradesRequestTask?.cancel()
        gradesGeneration &+= 1
        let generation = gradesGeneration
        gradesState = .loading
        let request = Task { try await executeLoadGrades(context: context, academicPeriodId: academicPeriodId) }
        gradesRequestTask = request
        gradesRequestKey = requestKey
        defer {
            if gradesGeneration == generation {
                gradesRequestTask = nil
                gradesRequestKey = nil
            }
        }
        do {
            let grades = try await request.value
            try Task.checkCancellation()
            guard gradesGeneration == generation else { return }
            gradesState = grades.items.isEmpty ? .empty(grades) : .success(grades)
        } catch let failure as StudentDashboardFailure {
            guard gradesGeneration == generation else { return }
            if failure == .unauthorized { expireSession(); return }
            if failure == .secureStorage { clearAcademicDataAfterStorageFailure(); return }
            gradesState = .failure(failure)
        } catch is CancellationError {
            guard gradesGeneration == generation else { return }
            gradesState = .idle
        } catch {
            guard gradesGeneration == generation else { return }
            gradesState = .failure(.unexpected)
        }
    }

    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters = StudentAttendanceFilters()) async {
        let requestKey = StudentAcademicLoadKey(context: context, academicPeriodId: nil, attendanceFilters: filters)
        if attendanceRequestKey == requestKey, let activeRequest = attendanceRequestTask {
            _ = try? await activeRequest.value
            return
        }
        attendanceRequestTask?.cancel()
        attendanceGeneration &+= 1
        let generation = attendanceGeneration
        attendanceState = .loading
        let request = Task { try await executeLoadAttendance(context: context, filters: filters) }
        attendanceRequestTask = request
        attendanceRequestKey = requestKey
        defer {
            if attendanceGeneration == generation {
                attendanceRequestTask = nil
                attendanceRequestKey = nil
            }
        }
        do {
            let attendance = try await request.value
            try Task.checkCancellation()
            guard attendanceGeneration == generation else { return }
            attendanceState = attendance.items.isEmpty ? .empty(attendance) : .success(attendance)
        } catch let failure as StudentDashboardFailure {
            guard attendanceGeneration == generation else { return }
            if failure == .unauthorized { expireSession(); return }
            if failure == .secureStorage { clearAcademicDataAfterStorageFailure(); return }
            attendanceState = .failure(failure)
        } catch is CancellationError {
            guard attendanceGeneration == generation else { return }
            attendanceState = .idle
        } catch {
            guard attendanceGeneration == generation else { return }
            attendanceState = .failure(.unexpected)
        }
    }

    func clearSubjectDetail() {
        subjectDetailRequestTask?.cancel()
        subjectDetailRequestTask = nil
        subjectDetailGeneration &+= 1
        subjectDetailState = .idle
    }

    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async {
        subjectDetailRequestTask?.cancel()
        subjectDetailGeneration &+= 1
        let generation = subjectDetailGeneration
        subjectDetailState = .loading
        let request = Task { try await executeLoadSubjectDetail(context: context, assignmentId: assignmentId) }
        subjectDetailRequestTask = request
        defer { if subjectDetailGeneration == generation { subjectDetailRequestTask = nil } }
        do {
            let detail = try await request.value
            try Task.checkCancellation()
            guard subjectDetailGeneration == generation else { return }
            subjectDetailState = .success(detail)
        } catch let failure as StudentDashboardFailure {
            guard subjectDetailGeneration == generation else { return }
            if failure == .unauthorized { expireSession(); return }
            if failure == .secureStorage { clearAcademicDataAfterStorageFailure(); return }
            subjectDetailState = .failure(failure)
        } catch is CancellationError {
            guard subjectDetailGeneration == generation else { return }
            subjectDetailState = .idle
        } catch {
            guard subjectDetailGeneration == generation else { return }
            subjectDetailState = .failure(.unexpected)
        }
    }

    private func cancelRequests() {
        dashboardRequestTask?.cancel()
        subjectsRequestTask?.cancel()
        subjectDetailRequestTask?.cancel()
        scheduleRequestTask?.cancel()
        gradesRequestTask?.cancel()
        attendanceRequestTask?.cancel()
        dashboardRequestTask = nil
        subjectsRequestTask = nil
        subjectDetailRequestTask = nil
        scheduleRequestTask = nil
        gradesRequestTask = nil
        attendanceRequestTask = nil
        subjectsRequestKey = nil
        scheduleRequestKey = nil
        gradesRequestKey = nil
        attendanceRequestKey = nil
    }

    private func expireSession() {
        guard !sessionExpired else { return }
        sessionExpired = true
        cancelRequests()
        loadGeneration &+= 1
        subjectsGeneration &+= 1
        subjectDetailGeneration &+= 1
        scheduleGeneration &+= 1
        gradesGeneration &+= 1
        attendanceGeneration &+= 1
        state = .idle
        subjectsState = .idle
        subjectDetailState = .idle
        scheduleState = .idle
        gradesState = .idle
        attendanceState = .idle
    }

    private func clearAcademicDataAfterStorageFailure() {
        cancelRequests()
        loadGeneration &+= 1
        subjectsGeneration &+= 1
        subjectDetailGeneration &+= 1
        scheduleGeneration &+= 1
        gradesGeneration &+= 1
        attendanceGeneration &+= 1
        state = .failure(.secureStorage)
        subjectsState = .idle
        subjectDetailState = .idle
        scheduleState = .idle
        gradesState = .idle
        attendanceState = .idle
    }
}
