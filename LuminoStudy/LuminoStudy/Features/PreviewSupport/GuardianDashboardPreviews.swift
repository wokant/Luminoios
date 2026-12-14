#if DEBUG
enum GuardianDashboardPreviewFixtures {
    static let dashboard = GuardianMobileDashboard(
        student: GuardianDashboardStudent(studentID: "preview-child", firstName: "Alex", lastName: "Estudiante"),
        enrollment: GuardianDashboardEnrollment(
            academicYear: GuardianDashboardAcademicYear(id: "preview-year", name: "Año de ejemplo", isCurrent: true),
            classroom: GuardianDashboardClassroom(name: "9.º A", gradeLevel: "Noveno")
        ),
        summary: [
            GuardianDashboardPeriodSummary(periodID: "preview-period-1", period: "Primer periodo", weightedAverage: "90.00"),
            GuardianDashboardPeriodSummary(periodID: "preview-period-2", period: "Segundo periodo", weightedAverage: "84.00")
        ]
    )

    static let empty = GuardianMobileDashboard(
        student: GuardianDashboardStudent(studentID: "preview-child", firstName: "Alex", lastName: "Estudiante"),
        enrollment: nil,
        summary: []
    )
}
#endif
