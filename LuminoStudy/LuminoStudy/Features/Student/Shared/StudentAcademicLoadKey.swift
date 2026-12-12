import Foundation

struct StudentAcademicLoadKey: Equatable {
    let context: StudentDashboardContext
    let academicPeriodId: String?
    let attendanceFilters: StudentAttendanceFilters?
}
