import SwiftUI

struct GuardianScheduleScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: GuardianScheduleViewModel
    let userID: String
    let schoolID: String
    let studentID: String
    let academicYearID: String

    private var visibleState: GuardianScheduleState {
        viewModel.visibleState(userID: userID, schoolID: schoolID, studentID: studentID, academicYearID: academicYearID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("guardian_schedule_title").font(.title2.bold())
                switch visibleState {
                case .idle, .loading:
                    ProgressView().accessibilityIdentifier("guardianScheduleLoading")
                case let .content(items):
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            SubjectVisualBadge(iconKey: item.subject.iconKey, colorKey: item.subject.colorKey)
                            Text(item.subject.name).font(.headline)
                            Text("\(StudentDashboardFormatting.weekdayName(Double(item.dayOfWeek), locale: locale)) · \(formattedTime(item.startsAt))–\(formattedTime(item.endsAt))")
                                .foregroundStyle(.secondary)
                            if let room = item.room { Text(room).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
                    }
                case .empty:
                    Text("guardian_schedule_empty").foregroundStyle(.secondary).accessibilityIdentifier("guardianScheduleEmpty")
                case .connectionRequired:
                    GuardianAcademicError(title: "guardian_connection_required_title", message: "guardian_connection_required_message", retry: retry)
                        .accessibilityIdentifier("guardianScheduleConnectionRequired")
                case .error:
                    GuardianAcademicError(title: "guardian_schedule_error", message: "guardian_schedule_error_message", retry: retry)
                        .accessibilityIdentifier("guardianScheduleError")
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .navigationTitle("guardian_schedule_title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(userID)|\(schoolID)|\(studentID)|\(academicYearID)") { load() }
    }

    private func load() { viewModel.load(userID: userID, schoolID: schoolID, studentID: studentID, academicYearID: academicYearID) }
    private func retry() { load() }
}

#if DEBUG
#Preview("Guardian · horario · EN · oscuro") {
    NavigationStack {
        GuardianScheduleScreen(
            viewModel: GuardianScheduleViewModel(repository: GuardianSchedulePreviewRepository(scenario: .content)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian horario · carga") {
    NavigationStack {
        GuardianScheduleScreen(
            viewModel: GuardianScheduleViewModel(repository: GuardianSchedulePreviewRepository(scenario: .loading)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
}

#Preview("Guardian horario · vacío") {
    NavigationStack {
        GuardianScheduleScreen(
            viewModel: GuardianScheduleViewModel(repository: GuardianSchedulePreviewRepository(scenario: .empty)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
}

#Preview("Guardian horario · conexión requerida · ES") {
    NavigationStack {
        GuardianScheduleScreen(
            viewModel: GuardianScheduleViewModel(repository: GuardianSchedulePreviewRepository(scenario: .connectionRequired)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
        .environment(\.locale, Locale(identifier: "es"))
    }
}

#Preview("Guardian schedule · error · EN") {
    NavigationStack {
        GuardianScheduleScreen(
            viewModel: GuardianScheduleViewModel(repository: GuardianSchedulePreviewRepository(scenario: .error)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
    .environment(\.locale, Locale(identifier: "en"))
}
#endif

private extension GuardianScheduleScreen {
    func formattedTime(_ value: String) -> String {
        StudentDashboardFormatting.timeOrDateTime(
            value,
            locale: locale,
            includeDate: false,
            timeZone: TimeZone(secondsFromGMT: 0) ?? .current
        )
    }
}

#if DEBUG
private nonisolated struct GuardianSchedulePreviewRepository: GuardianScheduleRepository {
    enum Scenario: Sendable {
        case content, loading, empty, connectionRequired, error
    }

    let scenario: Scenario

    func loadSchedule(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicScheduleResponse {
        let items: [GuardianAcademicScheduleItem]
        switch scenario {
        case .content:
            items = [GuardianAcademicScheduleItem(
                id: "preview-schedule-entry",
                assignmentID: "preview-assignment",
                dayOfWeek: 1,
                startsAt: "1970-01-01T08:00:00.000Z",
                endsAt: "1970-01-01T08:45:00.000Z",
                room: "Aula 9A",
                subject: GuardianAcademicScheduleSubject(name: "Matemáticas")
            )]
        case .loading:
            try await Task.sleep(nanoseconds: 60_000_000_000)
            items = []
        case .empty:
            items = []
        case .connectionRequired:
            throw HTTPClientError.networkUnavailable
        case .error:
            throw HTTPClientError.invalidResponse
        }
        return GuardianAcademicScheduleResponse(studentID: studentID, academicYearID: academicYearID, items: items)
    }
}
#endif
