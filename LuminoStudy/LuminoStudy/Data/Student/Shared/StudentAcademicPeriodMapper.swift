import Foundation

nonisolated enum StudentAcademicPeriodMapper {
    static func map(_ period: ApiStudentGradeAcademicPeriodDto) -> StudentAcademicPeriod {
        StudentAcademicPeriod(id: period.id, name: period.name, startsOn: period.startsOn, endsOn: period.endsOn, isClosed: period.isClosed)
    }
}
