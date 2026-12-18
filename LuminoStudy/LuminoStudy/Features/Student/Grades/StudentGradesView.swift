import SwiftUI

struct StudentGradesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentGradesViewModel
    let context: StudentDashboardContext
    let reportUserID: String?
    let onPeriodSelectionChange: ((String) -> Void)?
    @State private var selectedPeriodId = ""

    init(
        viewModel: StudentGradesViewModel,
        context: StudentDashboardContext,
        reportUserID: String? = nil,
        onPeriodSelectionChange: ((String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.context = context
        self.reportUserID = reportUserID
        self.onPeriodSelectionChange = onPeriodSelectionChange
    }

    var body: some View {
        VStack {
            if let reportUserID {
                NavigationLink(copy("Boletines publicados", "Published reports")) {
                    PublishedReportsScreen(schoolID: context.schoolId, userID: reportUserID, audience: .student)
                }
                .padding()
            }
            Group {
            switch viewModel.state {
            case .idle, .loading:
                loadingState
            case .success(let grades):
                gradesContent(grades)
            case .empty(let grades):
                emptyState(grades)
            case .failure(let failure):
                failureState(failure)
            }
            }
        }
        .background(LuminoColors.canvas(for: colorScheme))
        .navigationTitle(copy("Calificaciones", "Grades"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: context.schoolId) {
            await viewModel.load(context: context, academicPeriodId: selectedPeriodId.isEmpty ? nil : selectedPeriodId)
        }
        .onChange(of: viewModel.state) { _, state in
            guard selectedPeriodId.isEmpty,
                  case .success(let grades) = state,
                  grades.isOfflineSnapshot,
                  let periodId = grades.offlineSnapshotPeriodId,
                  grades.periods.contains(where: { $0.id == periodId }) else { return }
            selectedPeriodId = periodId
        }
        .onChange(of: selectedPeriodId) { _, periodId in
            onPeriodSelectionChange?(periodId)
            Task { await viewModel.load(context: context, academicPeriodId: periodId.isEmpty ? nil : periodId) }
        }
        .accessibilityIdentifier("studentGrades")
    }

    private var loadingState: some View {
        ProgressView(copy("Cargando calificaciones…", "Loading grades…"))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tint(LuminoColors.loadingIndicator(for: colorScheme))
    }

    private func gradesContent(_ grades: StudentGrades) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if grades.isOfflineSnapshot {
                    Label {
                        let freshness = grades.offlineSnapshotIsFresh.map {
                            $0 ? copy("Actualizada", "Up to date") : copy("Desactualizada", "Out of date")
                        }
                        if let updatedAt = grades.offlineSnapshotUpdatedAt {
                            Text(copy("Información almacenada", "Stored information"))
                                + Text(" · \(freshness ?? copy("Estado desconocido", "Status unknown")) · ")
                                + Text(updatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                        } else {
                            Text(copy("Información almacenada", "Stored information"))
                                + Text(" · \(freshness ?? copy("Estado desconocido", "Status unknown"))")
                        }
                    } icon: {
                        Image(systemName: "checkmark.icloud")
                    }
                    .font(.caption)
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                    .accessibilityIdentifier("studentGradesOfflineStatus")
                }

                if !grades.periods.isEmpty {
                    Picker(copy("Periodo académico", "Academic period"), selection: $selectedPeriodId) {
                        Text(copy("Todos los periodos", "All periods")).tag("")
                        ForEach(grades.periods) { period in
                            Text(period.name).tag(period.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("studentGradesPeriodFilter")
                }

                if let year = grades.academicYearName {
                    Text(year)
                        .font(.subheadline)
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                }

                ForEach(grades.items) { item in
                    academicCard(
                        title: grades.isOfflineSnapshot ? copy("Evaluación", "Assessment") : item.assessmentName,
                        symbol: "checkmark.seal"
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(scoreLabel(item))
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                            Text(subjectLabel(item, offline: grades.isOfflineSnapshot))
                                .font(.subheadline)
                            Text(grades.isOfflineSnapshot ? item.periodName : "\(item.periodName) · \(item.teacherName)")
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if !grades.isOfflineSnapshot {
                                Text(StudentDashboardFormatting.dateOrDateTime(item.createdAt, locale: locale))
                                    .font(.caption)
                                    .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                            if !grades.isOfflineSnapshot,
                               let comment = item.comment?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !comment.isEmpty {
                                Text(copy("Comentario del profesor", "Teacher feedback"))
                                    .font(.subheadline.weight(.semibold))
                                Text(comment)
                                    .font(.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await viewModel.load(context: context, academicPeriodId: selectedPeriodId.isEmpty ? nil : selectedPeriodId) }
    }

    private func emptyState(_ grades: StudentGrades) -> some View {
        ContentUnavailableView(
            copy("Calificaciones", "Grades"),
            systemImage: "checkmark.seal",
            description: Text(grades.hasActiveEnrollment
                ? copy("No hay calificaciones publicadas para este periodo.", "No grades have been published for this period.")
                : copy("No hay una matrícula activa para consultar calificaciones.", "There is no active enrollment to view grades."))
        )
    }

    private func failureState(_ failure: StudentDashboardFailure) -> some View {
        ContentUnavailableView {
            Label(copy("No se pudieron cargar las calificaciones", "Grades could not be loaded"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(message(for: failure))
        } actions: {
            Button(copy("Reintentar", "Retry")) {
                Task { await viewModel.load(context: context, academicPeriodId: selectedPeriodId.isEmpty ? nil : selectedPeriodId) }
            }
            .buttonStyle(.borderedProminent)
            .tint(LuminoColors.academicInteraction)
            .accessibilityIdentifier("studentGradesRetry")
        }
    }

    private func scoreLabel(_ item: StudentGradeItem) -> String {
        guard let score = item.score else { return copy("Sin publicar", "Not published") }
        guard let maxScore = item.maxScore else { return formatted(score) }
        return "\(formatted(score)) / \(formatted(maxScore))"
    }

    private func subjectLabel(_ item: StudentGradeItem, offline: Bool) -> String {
        if offline, let code = item.subjectCode {
            return "\(item.subjectName) · \(code)"
        }
        return offline ? item.subjectName : "\(item.subjectName) · \(item.classroomName)"
    }

    private func formatted(_ value: String) -> String {
        guard let number = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else { return value }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 4
        return formatter.string(from: NSDecimalNumber(decimal: number)) ?? value
    }

    private func message(for failure: StudentDashboardFailure) -> String {
        switch failure {
        case .networkUnavailable: copy("Comprueba tu conexión e inténtalo de nuevo.", "Check your connection and try again.")
        case .unauthorized: copy("Tu sesión ya no está disponible. Vuelve a iniciar sesión.", "Your session is no longer available. Sign in again.")
        case .institutionAccessDenied: copy("No tienes acceso a esta institución.", "You do not have access to this institution.")
        case .invalidAcademicYear: copy("No se pudo cargar el año académico seleccionado.", "The selected academic year could not be loaded.")
        case .rateLimited: copy("Se alcanzó el límite de solicitudes. Espera un momento e inténtalo de nuevo.", "Too many requests. Wait a moment and try again.")
        case .secureStorage: copy("Por seguridad, no podemos confirmar el estado de la sesión. Inténtalo de nuevo más tarde.", "For your security, we couldn't confirm the session state. Try again later.")
        case .server, .unexpected: copy("Inténtalo de nuevo más tarde.", "Try again later.")
        }
    }

    private func academicCard<Content: View>(title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.headline)
            content().foregroundStyle(LuminoColors.primaryText(for: colorScheme))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(LuminoColors.controlBorder(for: colorScheme).opacity(0.35), lineWidth: 1))
    }

    private func copy(_ spanish: String, _ english: String) -> String {
        locale.identifier.lowercased().hasPrefix("en") ? english : spanish
    }
}

#if DEBUG
#Preview("Calificaciones · contenido ES · claro") {
    StudentAcademicPreviewHost(scenario: .content) { models in StudentGradesView(viewModel: models.grades, context: StudentAcademicPreviewFixtures.context) }
        .environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}

#Preview("Calificaciones · offline EN · oscuro") {
    StudentAcademicPreviewHost(scenario: .offline) { models in StudentGradesView(viewModel: models.grades, context: StudentAcademicPreviewFixtures.context) }
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}

#Preview("Calificaciones · vacío") {
    StudentAcademicPreviewHost(scenario: .empty) { models in StudentGradesView(viewModel: models.grades, context: StudentAcademicPreviewFixtures.context) }
}

#Preview("Calificaciones · error de conexión") {
    StudentAcademicPreviewHost(scenario: .unavailable) { models in StudentGradesView(viewModel: models.grades, context: StudentAcademicPreviewFixtures.context) }
}

#Preview("Calificaciones · carga") {
    StudentAcademicPreviewHost(scenario: .loading) { models in StudentGradesView(viewModel: models.grades, context: StudentAcademicPreviewFixtures.context) }
}
#endif
