import SwiftUI

struct GuardianSubjectDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: GuardianSubjectDetailViewModel
    let userID: String
    let schoolID: String
    let studentID: String
    let assignmentID: String
    let academicYearID: String

    private var visibleState: GuardianSubjectDetailState {
        viewModel.visibleState(
            userID: userID,
            schoolID: schoolID,
            studentID: studentID,
            assignmentID: assignmentID,
            academicYearID: academicYearID
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("guardian_subjects_title").font(.title2.bold())
                switch visibleState {
                case .idle, .loading:
                    ProgressView().accessibilityIdentifier("guardianSubjectDetailLoading")
                case let .content(detail):
                    detailContent(detail)
                case let .emptySchedule(detail):
                    detailContent(detail)
                    Text("guardian_schedule_empty")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("guardianSubjectDetailEmptySchedule")
                case .connectionRequired:
                    GuardianAcademicError(title: "guardian_connection_required_title", message: "guardian_connection_required_message", retry: retry)
                        .accessibilityIdentifier("guardianSubjectDetailConnectionRequired")
                case .error:
                    GuardianAcademicError(title: "guardian_subjects_error", message: "guardian_subjects_error_message", retry: retry)
                        .accessibilityIdentifier("guardianSubjectDetailError")
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .navigationTitle("guardian_subjects_title")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("guardianSubjectDetailScreen")
        .task(id: "\(userID)|\(schoolID)|\(studentID)|\(assignmentID)|\(academicYearID)") { load() }
    }

    @ViewBuilder
    private func detailContent(_ detail: GuardianAcademicSubjectDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(detail.name).font(.headline)
            if let code = detail.code { Text(code).foregroundStyle(.secondary) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("guardianSubjectDetailContent")

        ForEach(detail.schedule) { item in
            VStack(alignment: .leading, spacing: 6) {
                Text("\(StudentDashboardFormatting.weekdayName(Double(item.dayOfWeek), locale: locale)) · \(formattedTime(item.startsAt))–\(formattedTime(item.endsAt))")
                    .foregroundStyle(.secondary)
                if let room = item.room { Text(room).font(.subheadline).foregroundStyle(.secondary) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("guardianSubjectDetailSchedule-\(item.id)")
        }
    }

    private func formattedTime(_ rawValue: String) -> String {
        StudentDashboardFormatting.timeOrDateTime(
            rawValue,
            locale: locale,
            includeDate: false,
            timeZone: TimeZone(secondsFromGMT: 0) ?? .current
        )
    }

    private func load() {
        viewModel.load(userID: userID, schoolID: schoolID, studentID: studentID, assignmentID: assignmentID, academicYearID: academicYearID)
    }

    private func retry() { load() }
}

#if DEBUG
private enum GuardianSubjectDetailPreviewScenario: Sendable {
    case content, emptySchedule, loading, connectionRequired, error
}

private struct GuardianSubjectDetailPreviewRepository: GuardianSubjectDetailRepository {
    let scenario: GuardianSubjectDetailPreviewScenario

    func loadSubjectDetail(schoolID: String, studentID: String, assignmentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectDetail {
        switch scenario {
        case .loading:
            try await Task.sleep(nanoseconds: 60_000_000_000)
        case .connectionRequired:
            throw HTTPClientError.networkUnavailable
        case .error:
            throw HTTPClientError.invalidResponse
        case .content, .emptySchedule:
            break
        }
        let schedule = scenario == .emptySchedule ? [] : [
            GuardianAcademicSubjectSchedule(
                dayOfWeek: 1,
                startsAt: "1970-01-01T08:00:00.000Z",
                endsAt: "1970-01-01T08:45:00.000Z",
                room: "Aula 9A"
            )
        ]
        return GuardianAcademicSubjectDetail(
            studentID: studentID,
            academicYearID: academicYearID,
            assignmentID: assignmentID,
            subjectID: "preview-subject",
            name: "Matemáticas",
            code: "MAT",
            schedule: schedule
        )
    }
}

#Preview("Guardian materia · contenido · ES · claro") {
    NavigationStack {
        GuardianSubjectDetailScreen(
            viewModel: GuardianSubjectDetailViewModel(repository: GuardianSubjectDetailPreviewRepository(scenario: .content)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child",
            assignmentID: "preview-assignment", academicYearID: "preview-year"
        )
        .environment(\.locale, Locale(identifier: "es"))
        .preferredColorScheme(.light)
    }
}

#Preview("Guardian materia · horario vacío · EN · oscuro") {
    NavigationStack {
        GuardianSubjectDetailScreen(
            viewModel: GuardianSubjectDetailViewModel(repository: GuardianSubjectDetailPreviewRepository(scenario: .emptySchedule)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child",
            assignmentID: "preview-assignment", academicYearID: "preview-year"
        )
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian materia · carga") {
    NavigationStack {
        GuardianSubjectDetailScreen(
            viewModel: GuardianSubjectDetailViewModel(repository: GuardianSubjectDetailPreviewRepository(scenario: .loading)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child",
            assignmentID: "preview-assignment", academicYearID: "preview-year"
        )
    }
}

#Preview("Guardian materia · conexión requerida") {
    NavigationStack {
        GuardianSubjectDetailScreen(
            viewModel: GuardianSubjectDetailViewModel(repository: GuardianSubjectDetailPreviewRepository(scenario: .connectionRequired)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child",
            assignmentID: "preview-assignment", academicYearID: "preview-year"
        )
    }
}

#Preview("Guardian materia · error") {
    NavigationStack {
        GuardianSubjectDetailScreen(
            viewModel: GuardianSubjectDetailViewModel(repository: GuardianSubjectDetailPreviewRepository(scenario: .error)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child",
            assignmentID: "preview-assignment", academicYearID: "preview-year"
        )
    }
}
#endif
