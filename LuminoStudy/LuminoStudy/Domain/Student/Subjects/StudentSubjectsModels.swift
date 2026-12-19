import Foundation

nonisolated struct StudentDashboardSubject: Equatable, Sendable {
    let assignmentId: String
    let name: String
    let code: String?
    let classroomName: String
    let teacherFirstName: String
    let teacherLastName: String
    let academicYearName: String
    var iconKey: String? = nil
    var colorKey: String? = nil
}

nonisolated struct StudentSubjectDetail: Equatable, Sendable {
    let name: String
    let code: String?
    let classroomName: String
    let gradeLevel: String?
    let teacherFirstName: String
    let teacherLastName: String
    let academicYearName: String
    let startsOn: String
    let endsOn: String
    let schedule: [StudentSubjectScheduleEntry]
    let publishedTasks: [StudentSubjectTask]
}

nonisolated struct StudentSubjectScheduleEntry: Equatable, Sendable {
    let dayOfWeek: Double
    let startsAt: String
    let endsAt: String
    let room: String?
}

nonisolated struct StudentSubjectTask: Equatable, Sendable {
    let title: String
    let dueAt: String?
    let maxScore: String
}
