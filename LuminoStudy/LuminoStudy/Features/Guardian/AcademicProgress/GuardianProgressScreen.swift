import SwiftUI

struct GuardianProgressScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: GuardianProgressViewModel
    let userID: String
    let schoolID: String
    let studentID: String
    let yearID: String
    @State private var periodID: String?

    private var title: LocalizedStringKey {
        switch viewModel.feature {
        case .grades: "guardian_grades_title"
        case .attendance: "guardian_attendance_title"
        case .progress: "guardian_progress_title"
        }
    }

    var body: some View {
        let state = viewModel.visibleState(userID: userID, schoolID: schoolID, studentID: studentID, yearID: yearID, periodID: periodID)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.title2.bold())
                switch state {
                case .idle, .loading:
                    ProgressView()
                case let .content(payload), let .empty(payload):
                    if !payload.periods.isEmpty {
                        Picker("guardian_period_title", selection: $periodID) {
                            Text("guardian_all_periods").tag(String?.none)
                            ForEach(payload.periods, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    if case .empty = state {
                        Text("guardian_academic_empty").foregroundStyle(.secondary)
                    } else {
                        if payload.hasNoItems { Text("guardian_academic_empty").foregroundStyle(.secondary) }
                        details(payload)
                    }
                case .connectionRequired:
                    GuardianAcademicError(title: "guardian_connection_required_title", message: "guardian_connection_required_message", retry: reload)
                case .error:
                    GuardianAcademicError(title: "guardian_progress_error", message: "guardian_progress_error_message", retry: reload)
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: periodID) { reload() }
        .refreshable { reload() }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(userID)|\(schoolID)|\(studentID)|\(yearID)") {
            periodID = nil
            reload()
        }
    }

    private func reload() {
        viewModel.load(userID: userID, schoolID: schoolID, studentID: studentID, yearID: yearID, periodID: periodID)
    }

    @ViewBuilder
    private func details(_ payload: GuardianProgressPayload) -> some View {
        switch payload {
        case let .grades(value):
            gradeSummary(value.summary)
            ForEach(value.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.subjectName).font(.headline)
                    if let score = item.score {
                        Text(item.maxScore.map { "\(score) / \($0)" } ?? score)
                    } else { Text("guardian_grade_unavailable") }
                }
            }
        case let .attendance(value):
            attendanceSummary(value.summary)
            ForEach(value.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    if let subject = item.subjectName { Text(subject).font(.headline) }
                    Text(formattedDate(item.date))
                    Text(statusKey(item.status)).foregroundStyle(.secondary)
                }
            }
        case let .progress(value):
            gradeSummary(value.grades)
            attendanceSummary(value.attendance)
            Text("guardian_tasks_progress").font(.headline)
            LabeledContent("guardian_tasks_total", value: String(value.tasks.total))
            LabeledContent("guardian_tasks_pending", value: String(value.tasks.pending))
            LabeledContent("guardian_tasks_overdue", value: String(value.tasks.overdue))
        }
    }

    @ViewBuilder
    private func gradeSummary(_ values: [GuardianGradeSummary]) -> some View {
        ForEach(values, id: \.periodId) { value in
            HStack { Text(value.period); Spacer(); Text(value.weightedAverage) }
        }
    }

    @ViewBuilder
    private func attendanceSummary(_ values: [GuardianAttendanceSummary]) -> some View {
        ForEach(values, id: \.status) { value in
            HStack { Text(statusKey(value.status)); Spacer(); Text("\(value.count)") }
        }
    }

    private func formattedDate(_ value: String) -> String {
        StudentDashboardFormatting.timeOrDateTime(value, locale: .current, includeDate: true)
    }

    private func statusKey(_ status: String) -> LocalizedStringKey {
        switch status {
        case "PRESENT": "guardian_attendance_present"
        case "ABSENT": "guardian_attendance_absent"
        case "LATE": "guardian_attendance_late"
        case "JUSTIFIED": "guardian_attendance_justified"
        default: "guardian_attendance_unknown"
        }
    }
}

private extension GuardianProgressPayload {
    var hasNoItems: Bool {
        switch self {
        case let .grades(value): value.items.isEmpty
        case let .attendance(value): value.items.isEmpty
        case .progress: false
        }
    }

    var periods: [GuardianPeriod] {
        switch self {
        case let .grades(value): value.periods
        case let .attendance(value): value.periods
        case .progress: []
        }
    }
}

#if DEBUG
private struct GuardianProgressPreviewRepository: GuardianProgressRepository {
    enum Scenario { case content, empty, error, offline, loading }
    var scenario: Scenario = .content

    func loadProgress(feature: GuardianProgressFeature, schoolID: String, studentID: String, academicYearID: String, periodID: String?) async throws -> GuardianProgressPayload {
        switch scenario {
        case .loading: try await Task.sleep(for: .seconds(60))
        case .error: throw HTTPClientError.invalidResponse
        case .offline: throw HTTPClientError.networkUnavailable
        case .content, .empty: break
        }
        if scenario == .empty {
            switch feature {
            case .grades: return .grades(GuardianGradesResponse(studentId: studentID, academicYearId: academicYearID, periods: [], items: [], summary: []))
            case .attendance: return .attendance(GuardianAttendanceResponse(studentId: studentID, academicYearId: academicYearID, periods: [], items: [], summary: []))
            case .progress: return .progress(GuardianProgressResponse(studentId: studentID, academicYearId: academicYearID, grades: [], attendance: [], tasks: GuardianTaskProgress(total: 0, pending: 0, overdue: 0)))
            }
        }
        let periods = [GuardianPeriod(id: "preview-period", name: "Primer período")]
        let summary = [GuardianGradeSummary(periodId: "preview-period", period: "Primer período", weightedAverage: "85")]
        let attendance = [GuardianAttendanceSummary(status: "PRESENT", count: 4)]
        switch feature {
        case .grades:
            return .grades(GuardianGradesResponse(studentId: studentID, academicYearId: academicYearID, periods: periods, items: [
                GuardianGrade(id: "preview-grade", subjectName: "Matemáticas", score: "4", maxScore: "5", weight: nil, periodId: "preview-period")
            ], summary: summary))
        case .attendance:
            return .attendance(GuardianAttendanceResponse(studentId: studentID, academicYearId: academicYearID, periods: periods, items: [
                GuardianAttendanceItem(id: "preview-attendance", date: "2026-12-14", status: "PRESENT", subjectName: "Matemáticas")
            ], summary: attendance))
        case .progress:
            return .progress(GuardianProgressResponse(studentId: studentID, academicYearId: academicYearID, grades: summary, attendance: attendance, tasks: GuardianTaskProgress(total: 3, pending: 1, overdue: 0)))
        }
    }
}

#Preview("Guardian grades · EN · dark") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianProgressViewModel(feature: .grades, repository: GuardianProgressPreviewRepository()), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian asistencia · ES · claro") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianProgressViewModel(feature: .attendance, repository: GuardianProgressPreviewRepository()), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
    .environment(\.locale, Locale(identifier: "es"))
    .preferredColorScheme(.light)
}

#Preview("Guardian progreso") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianProgressViewModel(feature: .progress, repository: GuardianProgressPreviewRepository()), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
}
#Preview("Guardian calificaciones · vacío") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianGradesViewModel(repository: GuardianProgressPreviewRepository(scenario: .empty)), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
}

#Preview("Guardian asistencia · conexión requerida") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianAttendanceViewModel(repository: GuardianProgressPreviewRepository(scenario: .offline)), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
}

#Preview("Guardian progreso · error") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianOverviewViewModel(repository: GuardianProgressPreviewRepository(scenario: .error)), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
}

#Preview("Guardian calificaciones · carga") {
    NavigationStack {
        GuardianProgressScreen(viewModel: GuardianGradesViewModel(repository: GuardianProgressPreviewRepository(scenario: .loading)), userID: "preview-user", schoolID: "preview-school", studentID: "preview-child", yearID: "preview-year")
    }
}
#endif
