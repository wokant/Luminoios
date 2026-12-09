import SwiftUI

struct StudentGradesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentDashboardViewModel
    let context: StudentDashboardContext
    let onPeriodSelectionChange: ((String) -> Void)?
    @State private var selectedPeriodId = ""

    init(
        viewModel: StudentDashboardViewModel,
        context: StudentDashboardContext,
        onPeriodSelectionChange: ((String) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.context = context
        self.onPeriodSelectionChange = onPeriodSelectionChange
    }

    var body: some View {
        Group {
            switch viewModel.gradesState {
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
        .background(LuminoColors.canvas(for: colorScheme))
        .navigationTitle(copy("Calificaciones", "Grades"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: context.schoolId) {
            await viewModel.loadGrades(context: context, academicPeriodId: selectedPeriodId.isEmpty ? nil : selectedPeriodId)
        }
        .onChange(of: viewModel.gradesState) { _, state in
            guard selectedPeriodId.isEmpty,
                  case .success(let grades) = state,
                  grades.isOfflineSnapshot,
                  let periodId = grades.offlineSnapshotPeriodId,
                  grades.periods.contains(where: { $0.id == periodId }) else { return }
            selectedPeriodId = periodId
        }
        .onChange(of: selectedPeriodId) { _, periodId in
            onPeriodSelectionChange?(periodId)
            Task { await viewModel.loadGrades(context: context, academicPeriodId: periodId.isEmpty ? nil : periodId) }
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
        .refreshable { await viewModel.loadGrades(context: context, academicPeriodId: selectedPeriodId.isEmpty ? nil : selectedPeriodId) }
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
                Task { await viewModel.loadGrades(context: context, academicPeriodId: selectedPeriodId.isEmpty ? nil : selectedPeriodId) }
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

struct StudentAttendanceView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentDashboardViewModel
    let context: StudentDashboardContext
    let contextGeneration: UUID
    var onDestinationChange: ((Bool) -> Void)? = nil
    var onPeriodSelectionChange: ((String) -> Void)? = nil
    @State private var presentationState = StudentAttendancePresentationState()

    var body: some View {
        Group {
            switch viewModel.attendanceState {
            case .idle:
                attendanceLoadingIndicator(copy("Cargando asistencia…", "Loading attendance…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loading:
                if let attendance = presentationState.retainedAttendance {
                    VStack(alignment: .leading, spacing: 0) {
                        attendanceLoadingIndicator(copy("Actualizando asistencia…", "Updating attendance…"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                        attendanceContent(attendance)
                    }
                } else {
                    attendanceLoadingIndicator(copy("Cargando asistencia…", "Loading attendance…"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .success(let attendance):
                attendanceContent(attendance)
            case .empty(let attendance):
                emptyState(attendance)
            case .failure(let failure):
                failureState(failure)
            }
        }
        .background(LuminoColors.canvas(for: colorScheme))
        .navigationTitle(copy("Asistencia", "Attendance"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: viewModel.attendanceState) { _, state in
            presentationState.retainLoadedAttendance(from: state)
            if case .success(let attendance) = state, attendance.isOfflineSnapshot,
               presentationState.selectedPeriodId.isEmpty,
               let periodID = attendance.offlineSnapshotPeriodId {
                presentationState.selectedPeriodId = periodID
                onPeriodSelectionChange?(periodID)
            } else if case .empty(let attendance) = state, attendance.isOfflineSnapshot,
                      presentationState.selectedPeriodId.isEmpty,
                      let periodID = attendance.offlineSnapshotPeriodId {
                presentationState.selectedPeriodId = periodID
                onPeriodSelectionChange?(periodID)
            }
        }
        .onAppear { onDestinationChange?(true) }
        .onDisappear { onDestinationChange?(false) }
        .task(id: contextGeneration) {
            presentationState.activate(contextGeneration: contextGeneration)
            await viewModel.loadAttendance(context: context, filters: StudentAttendanceFilters(academicPeriodId: presentationState.selectedPeriodId.isEmpty ? nil : presentationState.selectedPeriodId))
        }
        .onChange(of: presentationState.selectedPeriodId) { _, periodId in
            onPeriodSelectionChange?(periodId)
            Task { await viewModel.loadAttendance(context: context, filters: StudentAttendanceFilters(academicPeriodId: periodId.isEmpty ? nil : periodId)) }
        }
        .accessibilityIdentifier("studentAttendance")
    }

    private func attendanceLoadingIndicator(_ label: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .accessibilityHidden(true)
            Text(label)
                .accessibilityIdentifier("studentAttendanceLoadingIndicator")
        }
        .tint(LuminoColors.loadingIndicator(for: colorScheme))
    }

    private func attendanceContent(_ attendance: StudentAttendance) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if attendance.isOfflineSnapshot {
                    Label {
                        let freshness = attendance.offlineSnapshotIsFresh
                            ? copy("Actualizada", "Up to date")
                            : copy("Desactualizada", "Out of date")
                        if let updatedAt = attendance.offlineSnapshotUpdatedAt {
                            Text(copy("Información almacenada", "Stored information"))
                                + Text(" · \(freshness) · ")
                                + Text(updatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                        } else {
                            Text("\(copy("Información almacenada", "Stored information")) · \(freshness)")
                        }
                    } icon: {
                        Image(systemName: "checkmark.icloud")
                    }
                    .font(.caption)
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                    .accessibilityIdentifier("studentAttendanceOfflineStatus")
                }

                if !attendance.periods.isEmpty {
                    Picker(copy("Periodo académico", "Academic period"), selection: $presentationState.selectedPeriodId) {
                        Text(copy("Todos los periodos", "All periods")).tag("")
                        ForEach(attendance.periods) { period in Text(period.name).tag(period.id) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("studentAttendancePeriodFilter")
                }

                if let year = attendance.academicYearName {
                    Text(year).font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .leading)], alignment: .leading, spacing: 12) {
                    countCard(copy("Registros", "Records"), value: attendance.summary.total)
                    countCard(copy("Presentes", "Present"), value: attendance.summary.present)
                    countCard(copy("Ausencias", "Absent"), value: attendance.summary.absent)
                }

                ForEach(attendance.items) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(StudentDashboardFormatting.civilDate(item.attendanceDate, locale: locale))
                                .font(.headline)
                                .accessibilityIdentifier("studentAttendanceDate")
                            Spacer(minLength: 8)
                            Text(statusLabel(item.status))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(statusColor(item.status))
                        }
                        Text(item.subjectName).font(.body)
                        if !item.teacherName.isEmpty {
                            Text(item.teacherName)
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        }
                        if let note = item.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(LuminoColors.controlBorder(for: colorScheme).opacity(0.35), lineWidth: 1))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await viewModel.loadAttendance(context: context, filters: StudentAttendanceFilters(academicPeriodId: presentationState.selectedPeriodId.isEmpty ? nil : presentationState.selectedPeriodId)) }
    }

    private func emptyState(_ attendance: StudentAttendance) -> some View {
        VStack(spacing: 12) {
            if attendance.isOfflineSnapshot {
                Label {
                    Text(copy("Información almacenada", "Stored information"))
                        + Text(attendance.offlineSnapshotIsFresh
                            ? " · \(copy("Actualizada", "Up to date"))"
                            : " · \(copy("Desactualizada", "Out of date"))")
                } icon: {
                    Image(systemName: "checkmark.icloud")
                }
                .font(.caption)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .accessibilityIdentifier("studentAttendanceOfflineStatus")
            }
            ContentUnavailableView(
                copy("Asistencia", "Attendance"),
                systemImage: "person.text.rectangle",
                description: Text(attendance.hasActiveEnrollment
                    ? copy("No hay registros de asistencia para este periodo.", "There are no attendance records for this period.")
                    : copy("No hay una matrícula activa para consultar asistencia.", "There is no active enrollment to view attendance."))
            )
        }
    }

    private func failureState(_ failure: StudentDashboardFailure) -> some View {
        ContentUnavailableView {
            Label(copy("No se pudo cargar la asistencia", "Attendance could not be loaded"), systemImage: "exclamationmark.triangle")
        } description: {
            VStack(spacing: 8) {
                Text(message(for: failure))
                if let selectedPeriod = presentationState.retainedAttendance?.periods.first(where: { $0.id == presentationState.selectedPeriodId }) {
                    Text(copy("Periodo seleccionado: \(selectedPeriod.name)", "Selected period: \(selectedPeriod.name)"))
                        .accessibilityIdentifier("studentAttendanceSelectedPeriod")
                }
            }
        } actions: {
            Button(copy("Reintentar", "Retry")) {
                Task { await viewModel.loadAttendance(context: context, filters: StudentAttendanceFilters(academicPeriodId: presentationState.selectedPeriodId.isEmpty ? nil : presentationState.selectedPeriodId)) }
            }
            .buttonStyle(.borderedProminent)
            .tint(LuminoColors.academicInteraction)
            .accessibilityIdentifier("studentAttendanceRetry")
        }
    }

    private func countCard(_ title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value.formatted(.number.precision(.fractionLength(0)).locale(locale)))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(title).font(.caption).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "PRESENT": copy("Presente", "Present")
        case "ABSENT": copy("Ausente", "Absent")
        case "LATE": copy("Tardanza", "Late")
        case "JUSTIFIED": copy("Justificada", "Justified")
        default: copy("Estado no disponible", "Status unavailable")
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "PRESENT": LuminoColors.interactiveText(for: colorScheme)
        case "ABSENT": LuminoColors.destructiveActionText(for: colorScheme)
        default: LuminoColors.secondaryText(for: colorScheme)
        }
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

    private func copy(_ spanish: String, _ english: String) -> String {
        locale.identifier.lowercased().hasPrefix("en") ? english : spanish
    }
}

struct StudentAttendancePresentationState: Equatable {
    private(set) var contextGeneration: UUID?
    var selectedPeriodId = ""
    private(set) var retainedAttendance: StudentAttendance?

    mutating func activate(contextGeneration: UUID) {
        guard self.contextGeneration != contextGeneration else { return }
        self.contextGeneration = contextGeneration
        selectedPeriodId = ""
        retainedAttendance = nil
    }

    mutating func retainLoadedAttendance(from state: StudentAttendanceViewState) {
        switch state {
        case .success(let attendance), .empty(let attendance):
            retainedAttendance = attendance
        case .idle, .loading, .failure:
            break
        }
    }
}
