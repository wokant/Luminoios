import Combine
import Foundation

@MainActor
final class StudentAcademicViewModels: ObservableObject {
    @Published private(set) var sessionExpired = false

    let dashboard: StudentDashboardFeatureViewModel
    let subjects: StudentSubjectsViewModel
    let schedule: StudentScheduleViewModel
    let grades: StudentGradesViewModel
    let attendance: StudentAttendanceViewModel

    init(repository: any StudentDashboardRepository) {
        let failureHandler = StudentAcademicFailureHandler()
        dashboard = StudentDashboardFeatureViewModel(repository: repository, failureHandler: failureHandler)
        subjects = StudentSubjectsViewModel(repository: repository, failureHandler: failureHandler)
        schedule = StudentScheduleViewModel(repository: repository, failureHandler: failureHandler)
        grades = StudentGradesViewModel(repository: repository, failureHandler: failureHandler)
        attendance = StudentAttendanceViewModel(repository: repository, failureHandler: failureHandler)

        failureHandler.onSessionExpired = { [weak self] in
            self?.clearModules()
            self?.sessionExpired = true
        }
        failureHandler.onSecureStorageFailure = { [weak self] in
            self?.clearModules()
            self?.dashboard.showSecureStorageFailure()
        }
    }

    func clear() {
        clearModules()
        sessionExpired = false
    }

    private func clearModules() {
        dashboard.clear()
        subjects.clear()
        schedule.clear()
        grades.clear()
        attendance.clear()
    }

    // Compatibility facade for existing orchestration and focused tests.
    var state: StudentDashboardViewState { dashboard.state }
    var subjectsState: StudentSubjectsViewState { subjects.state }
    var subjectDetailState: StudentSubjectDetailViewState { subjects.detailState }
    var scheduleState: StudentScheduleViewState { schedule.state }
    var gradesState: StudentGradesViewState { grades.state }
    var attendanceState: StudentAttendanceViewState { attendance.state }

    func load(context: StudentDashboardContext) async { await dashboard.load(context: context) }
    func loadSubjects(context: StudentDashboardContext) async { await subjects.load(context: context) }
    func loadSubjectDetail(context: StudentDashboardContext, assignmentId: String) async {
        await subjects.loadDetail(context: context, assignmentId: assignmentId)
    }
    func clearSubjectDetail() { subjects.clearDetail() }
    func loadSchedule(context: StudentDashboardContext) async { await schedule.load(context: context) }
    func loadGrades(context: StudentDashboardContext, academicPeriodId: String? = nil) async {
        await grades.load(context: context, academicPeriodId: academicPeriodId)
    }
    func loadAttendance(context: StudentDashboardContext, filters: StudentAttendanceFilters = StudentAttendanceFilters()) async {
        await attendance.load(context: context, filters: filters)
    }
}

@MainActor
final class StudentAcademicFailureHandler {
    var onSessionExpired: (@MainActor () -> Void)?
    var onSecureStorageFailure: (@MainActor () -> Void)?

    func handle(_ failure: StudentDashboardFailure) -> Bool {
        switch failure {
        case .unauthorized:
            onSessionExpired?()
            return true
        case .secureStorage:
            onSecureStorageFailure?()
            return true
        default:
            return false
        }
    }
}

typealias StudentDashboardViewModel = StudentAcademicViewModels
