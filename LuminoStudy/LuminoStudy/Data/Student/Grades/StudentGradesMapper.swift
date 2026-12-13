import Foundation

nonisolated enum StudentGradesMapper {
    static func map(_ response: ApiStudentGradesResponseDto) -> StudentGrades {
        StudentGrades(
            hasActiveEnrollment: response.enrollment != nil,
            academicYearName: response.academicYear?.name ?? response.enrollment?.academicYear.name,
            periods: response.periods.map(StudentAcademicPeriodMapper.map),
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
}
