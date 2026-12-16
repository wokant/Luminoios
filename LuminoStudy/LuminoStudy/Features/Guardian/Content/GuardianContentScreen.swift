import SwiftUI

struct GuardianContentScreen: View {
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: GuardianContentViewModel
    let userID: String
    let schoolID: String
    let studentID: String
    let yearID: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch viewModel.visibleState(userID: userID, schoolID: schoolID, studentID: studentID, yearID: yearID) {
                case .idle, .loading: ProgressView()
                case let .content(payload): content(payload)
                case .empty: Text("guardian_content_empty").foregroundStyle(.secondary)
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
        .navigationTitle(LocalizedStringKey(viewModel.feature.title))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { reload() }
        .task(id: "\(userID)|\(schoolID)|\(studentID)|\(yearID)") { reload() }
    }

    private func reload() {
        viewModel.load(userID: userID, schoolID: schoolID, studentID: studentID, yearID: yearID)
    }

    @ViewBuilder private func content(_ payload: GuardianContentPayload) -> some View {
        switch payload {
        case let .tasks(response):
            ForEach(response.items) { item in
                NavigationLink {
                    GuardianTaskResultScreen(taskID: item.id) {
                        try await viewModel.taskResult(userID: userID, schoolID: schoolID, studentID: studentID, yearID: yearID, taskID: item.id)
                    }
                } label: {
                    GuardianTaskStatusRow(item: item)
                }
            }
        case let .news(response):
            ForEach(response.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.headline)
                    Text(item.content)
                    if let date = item.publishedAt { Text(formattedDate(date)).foregroundStyle(.secondary) }
                }
            }
        case let .events(response):
            ForEach(response.items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.headline)
                    if let description = item.description { Text(description) }
                    Text("\(formattedDate(item.startsAt)) – \(formattedDate(item.endsAt))")
                    if let location = item.location { Text(location).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func formattedDate(_ value: String) -> String {
        StudentDashboardFormatting.timeOrDateTime(value, locale: locale, includeDate: true)
    }


}

private struct GuardianTaskStatusRow: View {
    @Environment(\.locale) private var locale
    let item: GuardianTaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.headline)
            Text(item.subjectName)
            Text(statusKey).foregroundStyle(.secondary)
            if let date = item.dueAt {
                Text("guardian_task_due")
                Text(StudentDashboardFormatting.timeOrDateTime(date, locale: locale, includeDate: true))
                    .foregroundStyle(.secondary)
            } else {
                Text("guardian_task_no_due").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var statusKey: LocalizedStringKey {
        switch item.studentStatus {
        case "PENDING": "guardian_task_pending"
        case "OVERDUE": "guardian_task_overdue"
        case "SUBMITTED": "guardian_task_submitted"
        case "GRADED": "guardian_task_graded"
        default: "guardian_attendance_unknown"
        }
    }
}

#if DEBUG
private struct GuardianContentPreviewRepository: GuardianContentRepository {
    enum Scenario { case content, empty, loading, offline, error }
    var scenario: Scenario = .content

    func loadContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload {
        switch scenario {
        case .loading: try await Task.sleep(for: .seconds(60))
        case .offline: throw HTTPClientError.networkUnavailable
        case .error: throw HTTPClientError.invalidResponse
        case .content, .empty: break
        }
        switch feature {
        case .tasks: return .tasks(GuardianContentResponse(studentId: studentID, academicYearId: academicYearID, items: scenario == .empty ? [] : [
            GuardianTaskItem(id: "fixture-task", title: "Actividad de ejemplo", dueAt: "2026-12-14T12:00:00Z", subjectName: "Matemáticas", studentStatus: "PENDING"),
            GuardianTaskItem(id: "fixture-overdue", title: "Ejercicio de ejemplo", dueAt: "2026-12-10T12:00:00Z", subjectName: "Matemáticas", studentStatus: "OVERDUE"),
            GuardianTaskItem(id: "fixture-submitted", title: "Lectura de ejemplo", dueAt: nil, subjectName: "Lengua", studentStatus: "SUBMITTED"),
            GuardianTaskItem(id: "fixture-graded", title: "Proyecto de ejemplo", dueAt: nil, subjectName: "Ciencias", studentStatus: "GRADED")
        ]))
        case .news: return .news(GuardianContentResponse(studentId: studentID, academicYearId: academicYearID, items: scenario == .empty ? [] : [
            GuardianNewsItem(id: "fixture-news", title: "Comunicado de ejemplo", content: "Contenido sintético", publishedAt: nil)
        ]))
        case .events: return .events(GuardianContentResponse(studentId: studentID, academicYearId: academicYearID, items: scenario == .empty ? [] : [
            GuardianEventItem(id: "fixture-event", title: "Evento de ejemplo", description: nil, startsAt: "2026-12-14T12:00:00Z", endsAt: "2026-12-14T13:00:00Z", location: nil)
        ]))
        }
    }
}

#Preview("Guardian tasks · ES") {
    NavigationStack {
        GuardianContentScreen(viewModel: GuardianTasksViewModel(repository: GuardianContentPreviewRepository()), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
    }
    .environment(\.locale, Locale(identifier: "es"))
}

#Preview("Guardian tasks · EN · dark · empty") {
    NavigationStack {
        GuardianContentScreen(viewModel: GuardianTasksViewModel(repository: GuardianContentPreviewRepository(scenario: .empty)), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian news · ES") {
    NavigationStack {
        GuardianContentScreen(viewModel: GuardianNewsViewModel(repository: GuardianContentPreviewRepository()), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
    }
    .environment(\.locale, Locale(identifier: "es"))
}

#Preview("Guardian news · EN · dark · empty") {
    NavigationStack {
        GuardianContentScreen(viewModel: GuardianNewsViewModel(repository: GuardianContentPreviewRepository(scenario: .empty)), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian events · ES") {
    NavigationStack {
        GuardianContentScreen(viewModel: GuardianEventsViewModel(repository: GuardianContentPreviewRepository()), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
    }
    .environment(\.locale, Locale(identifier: "es"))
}

#Preview("Guardian events · EN · dark · empty") {
    NavigationStack {
        GuardianContentScreen(viewModel: GuardianEventsViewModel(repository: GuardianContentPreviewRepository(scenario: .empty)), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian tasks · offline") {
    GuardianContentScreen(viewModel: GuardianTasksViewModel(repository: GuardianContentPreviewRepository(scenario: .offline)), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
}
#Preview("Guardian news · error") {
    GuardianContentScreen(viewModel: GuardianNewsViewModel(repository: GuardianContentPreviewRepository(scenario: .error)), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
}
#Preview("Guardian events · loading") {
    GuardianContentScreen(viewModel: GuardianEventsViewModel(repository: GuardianContentPreviewRepository(scenario: .loading)), userID: "fixture-user", schoolID: "fixture-school", studentID: "fixture-child", yearID: "fixture-year")
}
#endif
