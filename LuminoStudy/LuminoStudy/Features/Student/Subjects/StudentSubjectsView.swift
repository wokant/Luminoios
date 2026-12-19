import SwiftUI
import Foundation

struct StudentSubjectsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentSubjectsViewModel
    let context: StudentDashboardContext
    @State private var selectedAssignmentId: String?

    var body: some View {
        Group {
            if let selectedAssignmentId {
                subjectDetail(assignmentId: selectedAssignmentId)
            } else {
                subjectList
            }
        }
        .background(LuminoColors.canvas(for: colorScheme))
        .safeAreaInset(edge: .top, spacing: 0) { OfflineSnapshotStatusBanner() }
        .task(id: selectedAssignmentId) {
            guard let selectedAssignmentId else { return }
            await viewModel.loadDetail(context: context, assignmentId: selectedAssignmentId)
        }
        .task(id: context.schoolId) {
            await viewModel.load(context: context)
        }
        .accessibilityIdentifier("studentSubjects")
    }

    @ViewBuilder
    private var subjectList: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView("Cargando información académica")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            ContentUnavailableView("Asignaturas", systemImage: "books.vertical", description: Text("No hay asignaturas disponibles."))
        case .success(let subjects):
            List(subjects, id: \.assignmentId) { subject in
                    Button {
                        selectedAssignmentId = subject.assignmentId
                    } label: {
                        HStack(spacing: 12) {
                            SubjectVisualBadge(iconKey: subject.iconKey, colorKey: subject.colorKey)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(subject.name).font(.headline).foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                                if !subject.teacherFirstName.isEmpty || !subject.teacherLastName.isEmpty {
                                    Text("\(subject.teacherFirstName) \(subject.teacherLastName)")
                                        .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                }
                                Text("\(subject.classroomName) · \(subject.academicYearName)")
                                    .font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre los detalles académicos de esta asignatura")
                    .accessibilityIdentifier("studentSubject-\(subject.assignmentId)")
            }
            .listStyle(.insetGrouped)
            .refreshable { await viewModel.load(context: context) }
            .scrollContentBackground(.hidden)
        case .failure(let failure):
            ContentUnavailableView(detailErrorTitle(failure), systemImage: "wifi.exclamationmark", description: Text("Comprueba tu conexión e inténtalo de nuevo."))
            Button("Reintentar") { Task { await viewModel.load(context: context) } }
                .accessibilityIdentifier("studentSubjectsRetry")
        }
    }

    @ViewBuilder
    private func subjectDetail(assignmentId: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                selectedAssignmentId = nil
                viewModel.clearDetail()
            } label: {
                Label("Volver a asignaturas", systemImage: "chevron.left")
            }
            .accessibilityIdentifier("studentSubjectBack")

            switch viewModel.detailState {
            case .idle, .loading:
                ProgressView("Cargando información académica")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failure(let failure):
                ContentUnavailableView(detailErrorTitle(failure), systemImage: "wifi.exclamationmark", description: Text("Comprueba tu conexión e inténtalo de nuevo."))
                Button("Reintentar") {
                    Task { await viewModel.loadDetail(context: context, assignmentId: assignmentId) }
                }
                .accessibilityIdentifier("studentSubjectRetry")
            case .success(let detail):
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(detail.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        if let code = detail.code { Text(code).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)) }
                        detailRow("Año académico", value: detail.academicYearName)
                        detailRow("Curso", value: detail.gradeLevel.map { "\(detail.classroomName) · \($0)" } ?? detail.classroomName)
                        detailRow("Profesor", value: "\(detail.teacherFirstName) \(detail.teacherLastName)")
                        GroupBox("Horario") {
                            if detail.schedule.isEmpty {
                                Text("No hay horarios disponibles.").frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(Array(detail.schedule.enumerated()), id: \.offset) { _, entry in
                                        HStack {
                                            Text(StudentDashboardFormatting.weekdayName(entry.dayOfWeek, locale: locale))
                                            Spacer()
                                            Text("\(StudentDashboardFormatting.timeOrDateTime(entry.startsAt, locale: locale, includeDate: false)) – \(StudentDashboardFormatting.timeOrDateTime(entry.endsAt, locale: locale, includeDate: false))")
                                                .monospacedDigit()
                                        }
                                        if let room = entry.room, !room.isEmpty { Text(room).font(.caption).foregroundStyle(LuminoColors.secondaryText(for: colorScheme)) }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        GroupBox("Tareas publicadas") {
                            if detail.publishedTasks.isEmpty {
                                Text("No hay tareas publicadas.").frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(Array(detail.publishedTasks.enumerated()), id: \.offset) { _, task in
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(task.title).font(.body.weight(.medium))
                                            if let dueAt = task.dueAt {
                                                Text(StudentDashboardFormatting.dateOrDateTime(dueAt, locale: locale))
                                                    .font(.caption)
                                                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                            }
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func detailRow(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            Text(value).font(.body)
        }
        .accessibilityElement(children: .combine)
    }

    private func detailErrorTitle(_ failure: StudentDashboardFailure) -> LocalizedStringKey {
        return switch failure {
        case .institutionAccessDenied: "No tienes acceso a esta asignatura."
        case .unauthorized: "Tu sesión ya no está disponible."
        default: "No se pudo cargar la asignatura"
        }
    }

}

#if DEBUG
#Preview("Materias · contenido ES · claro") {
    StudentAcademicPreviewHost(scenario: .content) { models in StudentSubjectsView(viewModel: models.subjects, context: StudentAcademicPreviewFixtures.context) }
        .environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}

#Preview("Materias · offline EN · oscuro") {
    StudentAcademicPreviewHost(scenario: .offline) { models in StudentSubjectsView(viewModel: models.subjects, context: StudentAcademicPreviewFixtures.context) }
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}

#Preview("Materias · vacío") {
    StudentAcademicPreviewHost(scenario: .empty) { models in StudentSubjectsView(viewModel: models.subjects, context: StudentAcademicPreviewFixtures.context) }
}

#Preview("Materias · error de conexión") {
    StudentAcademicPreviewHost(scenario: .unavailable) { models in StudentSubjectsView(viewModel: models.subjects, context: StudentAcademicPreviewFixtures.context) }
}

#Preview("Materias · carga") {
    StudentAcademicPreviewHost(scenario: .loading) { models in StudentSubjectsView(viewModel: models.subjects, context: StudentAcademicPreviewFixtures.context) }
}
#endif
