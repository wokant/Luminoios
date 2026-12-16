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
    let tasks: StudentTasksViewModel

    init(repository: any StudentDashboardRepository, tasksRepository: any StudentTasksRepository = UnconfiguredStudentTasksRepository()) {
        tasks = StudentTasksViewModel(repository: tasksRepository)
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
        tasks.clear()
    }

}
