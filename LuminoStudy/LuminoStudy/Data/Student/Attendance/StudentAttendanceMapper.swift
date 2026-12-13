import Foundation

nonisolated enum StudentAttendanceMapper {
    static func map(_ response: ApiStudentAttendanceResponseDto) -> StudentAttendance {
        StudentAttendance(
            hasActiveEnrollment: response.enrollment != nil,
            academicYearName: response.academicYear?.name ?? response.enrollment?.academicYear.name,
            periods: response.periods.map(StudentAcademicPeriodMapper.map),
            items: response.items.map { item in
                StudentAttendanceItem(
                    id: item.id,
                    attendanceDate: item.attendanceDate,
                    status: item.status,
                    note: item.note,
                    subjectName: item.teachingAssignment.subject.name,
                    teacherName: "\(item.teachingAssignment.teacher.user.firstName) \(item.teachingAssignment.teacher.user.lastName)"
                )
            },
            summary: StudentAttendanceSummary(
                total: response.summary.total,
                present: response.summary.present,
                absent: response.summary.absent,
                late: response.summary.late,
                justified: response.summary.justified,
                attendancePercentage: response.summary.attendancePercentage
            )
        )
    }
}
