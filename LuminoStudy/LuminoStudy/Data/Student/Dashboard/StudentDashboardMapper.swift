import Foundation

nonisolated enum StudentDashboardMapper {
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
                    teacherLastName: entry.teachingAssignment.teacher.user.lastName,
                    iconKey: entry.teachingAssignment.subject.iconKey, colorKey: entry.teachingAssignment.subject.colorKey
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
            },
            news: response.news ?? []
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
            academicYearName: subject.academicYear.name,
            iconKey: subject.iconKey, colorKey: subject.colorKey
        )
    }
}
