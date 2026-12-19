import Foundation

nonisolated enum StudentScheduleMapper {
    static func mapSchedule(_ entry: ApiStudentScheduleDto) -> StudentDashboardScheduleEntry {
        StudentDashboardScheduleEntry(
            dayOfWeek: entry.dayOfWeek,
            startsAt: entry.startsAt,
            endsAt: entry.endsAt,
            room: entry.room,
            classroomName: entry.classroom.name,
            subjectName: entry.teachingAssignment.subject.name,
            teacherFirstName: entry.teachingAssignment.teacher.user.firstName,
            teacherLastName: entry.teachingAssignment.teacher.user.lastName,
            iconKey: entry.teachingAssignment.subject.iconKey, colorKey: entry.teachingAssignment.subject.colorKey
        )
    }
}
