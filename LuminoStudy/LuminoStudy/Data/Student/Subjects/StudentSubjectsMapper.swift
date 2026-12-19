import Foundation

nonisolated enum StudentSubjectsMapper {
    static func map(_ detail: ApiStudentSubjectDetailDto) -> StudentSubjectDetail {
        StudentSubjectDetail(
            name: detail.subject.name,
            code: detail.subject.code,
            classroomName: detail.classroom.name,
            gradeLevel: detail.classroom.gradeLevel,
            teacherFirstName: detail.teacher.firstName,
            teacherLastName: detail.teacher.lastName,
            academicYearName: detail.academicYear.name,
            startsOn: detail.academicYear.startsOn,
            endsOn: detail.academicYear.endsOn,
            schedule: detail.scheduleEntries.map {
                StudentSubjectScheduleEntry(dayOfWeek: $0.dayOfWeek, startsAt: $0.startsAt, endsAt: $0.endsAt, room: $0.room)
            },
            publishedTasks: detail.tasks.filter { $0.status == "PUBLISHED" }.map {
                StudentSubjectTask(title: $0.title, dueAt: $0.dueAt, maxScore: $0.maxScore)
            }
        )
    }
    static func mapSubject(_ subject: ApiStudentSubjectResponseDto) -> StudentDashboardSubject {
        StudentDashboardSubject(
            assignmentId: subject.assignmentId,
            name: subject.name,
            code: subject.code,
            classroomName: subject.classroom.name,
            teacherFirstName: subject.teacher.firstName,
            teacherLastName: subject.teacher.lastName,
            academicYearName: subject.academicYear.name,
            iconKey: subject.iconKey, colorKey: subject.colorKey
        )
    }
}
