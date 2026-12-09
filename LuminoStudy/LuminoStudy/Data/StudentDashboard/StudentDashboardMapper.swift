nonisolated enum StudentDashboardMapper {
    static func map(_ response: ApiStudentGradesResponseDto) -> StudentGrades {
        StudentGrades(
            hasActiveEnrollment: response.enrollment != nil,
            academicYearName: response.academicYear?.name ?? response.enrollment?.academicYear.name,
            periods: response.periods.map(mapPeriod),
            items: response.items.map { item in
                StudentGradeItem(
                    id: item.id,
                    score: item.score,
                    comment: item.comment,
                    maxScore: item.assessment.maxScore,
                    assessmentName: item.assessment.name,
                    periodName: item.assessment.academicPeriod.name,
                    subjectName: item.assessment.teachingAssignment.subject.name,
                    classroomName: item.assessment.teachingAssignment.classroom.name,
                    teacherName: "\(item.assessment.teachingAssignment.teacher.user.firstName) \(item.assessment.teachingAssignment.teacher.user.lastName)",
                    createdAt: item.assessment.createdAt,
                    weight: item.assessment.weight,
                    subjectCode: item.assessment.teachingAssignment.subject.code
                )
            },
            summaries: response.summary.map {
                StudentDashboardGradeSummary(periodId: $0.periodId, period: $0.period, weightedAverage: $0.weightedAverage)
            }
        )
    }

    static func map(_ response: ApiStudentAttendanceResponseDto) -> StudentAttendance {
        StudentAttendance(
            hasActiveEnrollment: response.enrollment != nil,
            academicYearName: response.academicYear?.name ?? response.enrollment?.academicYear.name,
            periods: response.periods.map(mapPeriod),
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

    static func map(_ response: ApiStudentDashboardResponseDto) -> StudentDashboard {
        StudentDashboard(
            student: StudentDashboardProfile(
                firstName: response.student.firstName,
                lastName: response.student.lastName,
                schoolName: response.student.school.name,
                isActive: response.student.isActive
            ),
            enrollments: response.enrollments.map { enrollment in
                StudentDashboardEnrollment(
                    academicYearName: enrollment.academicYear.name,
                    isCurrentAcademicYear: enrollment.academicYear.isCurrent,
                    classroomName: enrollment.classroom.name,
                    gradeLevel: enrollment.classroom.gradeLevel,
                    subjectCount: enrollment.classroom.teachingAssignments.count
                )
            },
            subjects: response.subjects.map(mapSubject),
            schedule: response.schedule.map { entry in
                StudentDashboardScheduleEntry(
                    dayOfWeek: entry.dayOfWeek,
                    startsAt: entry.startsAt,
                    endsAt: entry.endsAt,
                    room: entry.room,
                    classroomName: entry.classroom.name,
                    subjectName: entry.teachingAssignment.subject.name,
                    teacherFirstName: entry.teachingAssignment.teacher.user.firstName,
                    teacherLastName: entry.teachingAssignment.teacher.user.lastName
                )
            },
            tasks: response.tasks.map { task in
                StudentDashboardTask(
                    id: task.id,
                    title: task.title,
                    description: task.description,
                    createdAt: task.createdAt,
                    dueAt: task.dueAt,
                    maxScore: task.maxScore,
                    status: task.status,
                    studentStatus: task.studentStatus,
                    academicPeriodName: task.academicPeriod.name,
                    subjectName: task.teachingAssignment.subject.name,
                    classroomName: task.teachingAssignment.classroom.name,
                    teacherFirstName: task.teachingAssignment.teacher.user.firstName,
                    teacherLastName: task.teachingAssignment.teacher.user.lastName,
                    submissionStatus: task.submission?.status,
                    submittedAt: task.submission?.submittedAt
                )
            },
            events: response.events.map { event in
                StudentDashboardEvent(
                    id: event.id,
                    title: event.title,
                    description: event.description,
                    startsAt: event.startsAt,
                    endsAt: event.endsAt,
                    location: event.location,
                    audiences: event.audiences.map { audience in
                        StudentDashboardEventAudience(
                            subjectName: audience.teachingAssignment.subject.name,
                            classroomName: audience.teachingAssignment.classroom.name
                        )
                    }
                )
            },
            grades: response.grades.map { grade in
                StudentDashboardGrade(
                    score: grade.score,
                    maxScore: grade.assessment.maxScore,
                    weight: grade.assessment.weight,
                    assessmentName: grade.assessment.name,
                    periodName: grade.assessment.academicPeriod.name,
                    subjectName: grade.assessment.teachingAssignment.subject.name,
                    classroomName: grade.enrollment.classroom.name,
                    createdAt: grade.assessment.createdAt
                )
            },
            gradeSummaries: response.summary.map {
                StudentDashboardGradeSummary(
                    periodId: $0.periodId,
                    period: $0.period,
                    weightedAverage: $0.weightedAverage
                )
            }
        )
    }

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

    static func mapSubject(_ subject: ApiStudentDashboardSubjectDto) -> StudentDashboardSubject {
        StudentDashboardSubject(
            assignmentId: subject.assignmentId,
            name: subject.name,
            code: subject.code,
            classroomName: subject.classroom.name,
            teacherFirstName: subject.teacher.firstName,
            teacherLastName: subject.teacher.lastName,
            academicYearName: subject.academicYear.name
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
            academicYearName: subject.academicYear.name
        )
    }

    static func mapSchedule(_ entry: ApiStudentScheduleDto) -> StudentDashboardScheduleEntry {
        StudentDashboardScheduleEntry(
            dayOfWeek: entry.dayOfWeek,
            startsAt: entry.startsAt,
            endsAt: entry.endsAt,
            room: entry.room,
            classroomName: entry.classroom.name,
            subjectName: entry.teachingAssignment.subject.name,
            teacherFirstName: entry.teachingAssignment.teacher.user.firstName,
            teacherLastName: entry.teachingAssignment.teacher.user.lastName
        )
    }

    private static func mapPeriod(_ period: ApiStudentGradeAcademicPeriodDto) -> StudentAcademicPeriod {
        StudentAcademicPeriod(id: period.id, name: period.name, startsOn: period.startsOn, endsOn: period.endsOn, isClosed: period.isClosed)
    }
}
