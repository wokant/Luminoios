import SwiftUI

struct GuardianSubjectsScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var viewModel: GuardianSubjectsViewModel
    let userID: String
    let schoolID: String
    let studentID: String
    let academicYearID: String
    var onOpenSubject: (GuardianAcademicSubject) -> Void = { _ in }

    private var visibleState: GuardianSubjectsState {
        viewModel.visibleState(userID: userID, schoolID: schoolID, studentID: studentID, academicYearID: academicYearID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("guardian_subjects_title").font(.title2.bold())
                switch visibleState {
                case .idle, .loading:
                    ProgressView().accessibilityIdentifier("guardianSubjectsLoading")
                case let .content(subjects):
                    ForEach(subjects) { subject in
                        Button { onOpenSubject(subject) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                SubjectVisualBadge(iconKey: subject.iconKey, colorKey: subject.colorKey)
                                Text(subject.name).font(.headline)
                                if let code = subject.code { Text(code).foregroundStyle(.secondary) }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("guardianSubject-\(subject.assignmentID)")
                    }
                case .empty:
                    Text("guardian_subjects_empty").foregroundStyle(.secondary).accessibilityIdentifier("guardianSubjectsEmpty")
                case .connectionRequired:
                    GuardianAcademicError(title: "guardian_connection_required_title", message: "guardian_connection_required_message", retry: retry)
                        .accessibilityIdentifier("guardianSubjectsConnectionRequired")
                case .error:
                    GuardianAcademicError(title: "guardian_subjects_error", message: "guardian_subjects_error_message", retry: retry)
                        .accessibilityIdentifier("guardianSubjectsError")
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .navigationTitle("guardian_subjects_title")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(userID)|\(schoolID)|\(studentID)|\(academicYearID)") { load() }
    }

    private func load() { viewModel.load(userID: userID, schoolID: schoolID, studentID: studentID, academicYearID: academicYearID) }
    private func retry() { load() }
}

struct GuardianAcademicError: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let retry: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text(message).foregroundStyle(.secondary)
            Button("guardian_retry", action: retry).buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

#if DEBUG
#Preview("Guardian · materias · ES · claro") {
    NavigationStack {
        GuardianSubjectsScreen(
            viewModel: GuardianSubjectsViewModel(repository: GuardianSubjectsPreviewRepository(scenario: .content)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
        .environment(\.locale, Locale(identifier: "es"))
        .preferredColorScheme(.light)
    }
}

#Preview("Guardian subjects · content · EN · dark") {
    NavigationStack {
        GuardianSubjectsScreen(
            viewModel: GuardianSubjectsViewModel(repository: GuardianSubjectsPreviewRepository(scenario: .content)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian materias · vacío") {
    NavigationStack {
        GuardianSubjectsScreen(
            viewModel: GuardianSubjectsViewModel(repository: GuardianSubjectsPreviewRepository(scenario: .empty)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
        .environment(\.locale, Locale(identifier: "es"))
    }
}

#Preview("Guardian subjects · loading") {
    NavigationStack {
        GuardianSubjectsScreen(
            viewModel: GuardianSubjectsViewModel(repository: GuardianSubjectsPreviewRepository(scenario: .loading)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
}

#Preview("Guardian subjects · connection required") {
    NavigationStack {
        GuardianSubjectsScreen(
            viewModel: GuardianSubjectsViewModel(repository: GuardianSubjectsPreviewRepository(scenario: .connectionRequired)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
}

#Preview("Guardian materias · error") {
    NavigationStack {
        GuardianSubjectsScreen(
            viewModel: GuardianSubjectsViewModel(repository: GuardianSubjectsPreviewRepository(scenario: .error)),
            userID: "preview-guardian", schoolID: "preview-school", studentID: "preview-child", academicYearID: "preview-year"
        )
    }
}
#endif

private struct GuardianSubjectsPreviewRepository: GuardianSubjectsRepository {
    enum Scenario: Sendable { case content, empty, loading, connectionRequired, error }
    let scenario: Scenario

    func loadSubjects(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectsResponse {
        switch scenario {
        case .loading:
            try await Task.sleep(nanoseconds: 60_000_000_000)
        case .connectionRequired:
            throw HTTPClientError.networkUnavailable
        case .error:
            throw HTTPClientError.invalidResponse
        case .content, .empty:
            break
        }
        let items = scenario == .empty ? [] : [
            GuardianAcademicSubject(assignmentID: "preview-assignment", subjectID: "preview-subject", name: "Matemáticas", code: "MAT")
        ]
        return GuardianAcademicSubjectsResponse(studentID: studentID, academicYearID: academicYearID, items: items)
    }
}
