import SwiftUI
import Foundation

struct StudentDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @State private var debugRefreshTestTriggerVisible = true
    @ObservedObject var viewModel: StudentDashboardFeatureViewModel
    let gradesViewModel: StudentGradesViewModel
    let attendanceViewModel: StudentAttendanceViewModel
    let context: StudentDashboardContext
    let contextGeneration: UUID
    var onAttendanceDestinationChange: ((Bool) -> Void)? = nil
    var onAttendancePeriodSelectionChange: ((String) -> Void)? = nil

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                loadingState
            case .success(let dashboard):
                dashboardContent(dashboard)
            case .empty(let dashboard):
                emptyEnrollmentState(dashboard)
            case .failure(let failure):
                failureState(failure)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme))
        .accessibilityIdentifier("studentDashboard")
    }

    private var loadingState: some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(LuminoColors.loadingIndicator(for: colorScheme))
            Text("Cargando información académica")
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("studentDashboardLoading")
    }

    @ViewBuilder
    private func dashboardContent(_ dashboard: StudentDashboard) -> some View {
        if dashboard.isPartialOfflineSnapshot {
            offlineDashboardContent(dashboard)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    studentHeader(dashboard.student)
                    if let updatedAt = dashboard.offlineSnapshotUpdatedAt {
                        DashboardSnapshotStatusBanner(updatedAt: updatedAt, isFresh: dashboard.offlineSnapshotIsFresh, isOffline: false)
                    }
                    debugRefreshControl
                    academicModuleLinks
                    enrollmentSection(dashboard.enrollments)
                    gradeSummarySection(dashboard.gradeSummaries)
                    subjectsSection(dashboard.subjects)
                    scheduleSection(dashboard.schedule)
                    tasksSection(dashboard.tasks)
                    eventsSection(dashboard.events)
                    gradesSection(dashboard.grades)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .safeAreaPadding(.bottom, 20)
            .refreshable { await refreshDashboard() }
            .accessibilityIdentifier("studentDashboardContent")
        }
    }

    private func offlineDashboardContent(_ dashboard: StudentDashboard) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                DashboardSnapshotStatusBanner(
                    updatedAt: dashboard.offlineSnapshotUpdatedAt,
                    isFresh: dashboard.offlineSnapshotIsFresh,
                    isOffline: true
                )
                if !dashboard.enrollments.isEmpty { enrollmentSection(dashboard.enrollments) }
                if !dashboard.gradeSummaries.isEmpty { gradeSummarySection(dashboard.gradeSummaries) }
                if !dashboard.tasks.isEmpty { offlineTasksSection(dashboard.tasks) }
                if !dashboard.events.isEmpty { offlineEventsSection(dashboard.events) }
                offlineUnavailableSections
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .safeAreaPadding(.bottom, 20)
        .refreshable { await refreshDashboard() }
        .accessibilityIdentifier("studentDashboardContent")
    }

    private func offlineTasksSection(_ tasks: [StudentDashboardTask]) -> some View {
        sectionCard(title: "Tareas y evaluaciones", symbol: "checkmark.square", identifier: "studentDashboardTasks") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(tasks.enumerated()), id: \.offset) { index, task in
                    if index > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(locale.identifier.lowercased().hasPrefix("en") ? "Academic task" : "Tarea académica")
                            .font(.headline)
                        if let dueAt = task.dueAt {
                            Label(formattedDate(dueAt), systemImage: "calendar")
                                .font(.subheadline)
                        }
                        Text(locale.identifier.lowercased().hasPrefix("en") ? "Status: \(task.studentStatus)" : "Estado: \(task.studentStatus)")
                            .font(.caption)
                            .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        Text(task.academicPeriodName)
                            .font(.caption)
                            .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                    }
                }
            }
        }
    }

    private func offlineEventsSection(_ events: [StudentDashboardEvent]) -> some View {
        sectionCard(title: "Eventos", symbol: "calendar", identifier: "studentDashboardEvents") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                    if index > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(locale.identifier.lowercased().hasPrefix("en") ? "Academic event" : "Evento académico")
                            .font(.headline)
                        Text("\(formattedDate(event.startsAt)) – \(formattedDate(event.endsAt))")
                            .font(.subheadline)
                            .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                    }
                }
            }
        }
    }

    private var offlineUnavailableSections: some View {
        sectionCard(title: "Información no disponible sin conexión", symbol: "icloud.slash", identifier: "studentDashboardOfflineUnavailable") {
            Text(locale.identifier.lowercased().hasPrefix("en")
                 ? "Subjects, schedule and detailed grades are not part of this Dashboard snapshot. Open their modules when available."
                 : "Las asignaturas, el horario y el detalle de calificaciones no forman parte de este resumen. Consulta sus módulos cuando estén disponibles.")
                .font(.subheadline)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refreshDashboard() async {
#if DEBUG
        await StudentDashboardRefreshTestMarker.recordIfEnabled(stage: "handler")
#endif
        await viewModel.load(context: context)
    }

    @ViewBuilder
    private var debugRefreshControl: some View {
#if DEBUG
        if debugRefreshTestTriggerVisible,
           ProcessInfo.processInfo.arguments.contains("--lumino-test-refresh-handler-marker") {
            Button("Run dashboard refresh test") {
                debugRefreshTestTriggerVisible = false
                Task { await refreshDashboard() }
            }
            .accessibilityIdentifier("debugDashboardRefreshTrigger")
        }
#endif
    }

    private func emptyEnrollmentState(_ dashboard: StudentDashboard) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                studentHeader(dashboard.student)
                messageCard(
                    title: "Sin matrícula activa",
                    message: "No hay una matrícula activa para mostrar información académica.",
                    symbol: "book.closed"
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await refreshDashboard() }
        .accessibilityIdentifier("studentDashboardEmpty")
    }

    private func failureState(_ failure: StudentDashboardFailure) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                messageCard(
                    title: "No se pudo cargar el dashboard",
                    message: message(for: failure),
                    symbol: "exclamationmark.triangle"
                )
                Button {
                    Task { await viewModel.load(context: context) }
                } label: {
                    Label("Reintentar", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(LuminoColors.academicInteraction)
                .accessibilityIdentifier("studentDashboardRetry")
            }
            .padding(20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await viewModel.load(context: context) }
        .accessibilityIdentifier("studentDashboardFailure")
    }

    private func studentHeader(_ profile: StudentDashboardProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Panel del estudiante")
                .font(.title2.weight(.bold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            Text("\(profile.firstName) \(profile.lastName)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studentDashboardStudentName")
            Label(profile.schoolName, systemImage: "building.2")
                .font(.subheadline)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("studentDashboardInstitution")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.selectedSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func enrollmentSection(_ enrollments: [StudentDashboardEnrollment]) -> some View {
        sectionCard(title: "Año y curso", symbol: "calendar", identifier: "studentDashboardEnrollments") {
            if enrollments.isEmpty {
                emptyText("No hay matrículas académicas disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(enrollments.enumerated()), id: \.offset) { index, enrollment in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(enrollment.academicYearName)
                                    .font(.headline)
                                if enrollment.isCurrentAcademicYear {
                                    Text("Actual")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                                }
                            }
                            Text(classroomDescription(enrollment))
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func gradeSummarySection(_ summaries: [StudentDashboardGradeSummary]) -> some View {
        sectionCard(title: "Resumen académico", symbol: "chart.bar", identifier: "studentDashboardSummary") {
            if summaries.isEmpty {
                emptyText("Aún no hay promedios publicados.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(summaries.enumerated()), id: \.offset) { index, summary in
                        if index > 0 { Divider() }
                        HStack(alignment: .firstTextBaseline) {
                            Text(summary.period)
                                .font(.body.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 12)
                            Text(formattedNumber(summary.weightedAverage))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                        }
                    }
                }
            }
        }
    }

    private func subjectsSection(_ subjects: [StudentDashboardSubject]) -> some View {
        sectionCard(title: "Asignaturas", symbol: "books.vertical", identifier: "studentDashboardSubjects") {
            if subjects.isEmpty {
                emptyText("No hay asignaturas disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(subjects.enumerated()), id: \.offset) { index, subject in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(subject.name)
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(subject.teacherFirstName) \(subject.teacherLastName)")
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(subject.classroomName) · \(subject.academicYearName)")
                                .font(.caption)
                                .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func scheduleSection(_ entries: [StudentDashboardScheduleEntry]) -> some View {
        sectionCard(title: "Horario", symbol: "clock", identifier: "studentDashboardSchedule") {
            if entries.isEmpty {
                emptyText("No hay clases programadas.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(weekdayName(entry.dayOfWeek))
                                    .font(.headline)
                                Spacer(minLength: 8)
                                Text("\(formattedTime(entry.startsAt)) – \(formattedTime(entry.endsAt))")
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                            }
                            Text(entry.subjectName)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(entry.teacherFirstName) \(entry.teacherLastName)")
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if let room = entry.room, !room.isEmpty {
                                Label(room, systemImage: "mappin.and.ellipse")
                                    .font(.caption)
                                    .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                        }
                    }
                }
            }
        }
    }

    private func tasksSection(_ tasks: [StudentDashboardTask]) -> some View {
        sectionCard(title: "Tareas y evaluaciones", symbol: "checkmark.square", identifier: "studentDashboardTasks") {
            if tasks.isEmpty {
                emptyText("No hay tareas disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(tasks.enumerated()), id: \.offset) { index, task in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .top, spacing: 8) {
                                Text(task.title)
                                    .font(.headline)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                            }
                            Text(task.subjectName)
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if let dueAt = task.dueAt {
                                Label {
                                    HStack(spacing: 4) {
                                        Text("Vence:")
                                        Text(formattedDate(dueAt))
                                            .accessibilityLabel(Text(formattedDate(dueAt)))
                                    }
                                } icon: {
                                    Image(systemName: "calendar")
                                }
                                .font(.caption)
                                .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                        }
                    }
                }
            }
        }
    }

    private func eventsSection(_ events: [StudentDashboardEvent]) -> some View {
        sectionCard(title: "Eventos", symbol: "calendar.badge.clock", identifier: "studentDashboardEvents") {
            if events.isEmpty {
                emptyText("No hay eventos disponibles.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(event.title)
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(formattedDate(event.startsAt))
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            if let location = event.location, !location.isEmpty {
                                Label(location, systemImage: "mappin.and.ellipse")
                                    .font(.caption)
                                    .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            }
                            if let description = event.description, !description.isEmpty {
                                Text(description)
                                    .font(.subheadline)
                                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func gradesSection(_ grades: [StudentDashboardGrade]) -> some View {
        sectionCard(title: "Calificaciones", symbol: "checkmark.seal", identifier: "studentDashboardGrades") {
            if grades.isEmpty {
                emptyText("No hay calificaciones publicadas.")
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(grades.enumerated()), id: \.offset) { index, grade in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(grade.assessmentName)
                                    .font(.headline)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text(scoreDescription(grade))
                                    .font(.body.weight(.semibold))
                                    .monospacedDigit()
                            }
                            Text("\(grade.subjectName) · \(grade.periodName)")
                                .font(.subheadline)
                                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private var academicModuleLinks: some View {
        VStack(spacing: 10) {
            NavigationLink {
                StudentGradesView(viewModel: gradesViewModel, context: context)
            } label: {
                Label(locale.identifier.lowercased().hasPrefix("en") ? "View grades" : "Consultar calificaciones", systemImage: "checkmark.seal")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("studentDashboardOpenGrades")

            NavigationLink {
                StudentAttendanceView(
                    viewModel: attendanceViewModel,
                    context: context,
                    contextGeneration: contextGeneration,
                    onDestinationChange: onAttendanceDestinationChange,
                    onPeriodSelectionChange: onAttendancePeriodSelectionChange
                )
            } label: {
                Label(locale.identifier.lowercased().hasPrefix("en") ? "View attendance" : "Consultar asistencia", systemImage: "person.text.rectangle")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("studentDashboardOpenAttendance")
        }
        .buttonStyle(.bordered)
        .tint(LuminoColors.academicInteraction)
    }

    private func sectionCard<Content: View>(
        title: LocalizedStringKey,
        symbol: String,
        identifier: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            content()
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(LuminoColors.controlBorder(for: colorScheme).opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier(identifier)
    }

    private func messageCard(title: LocalizedStringKey, message: LocalizedStringKey, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
            Text(message)
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(LuminoColors.controlBorder(for: colorScheme).opacity(0.35), lineWidth: 1)
        }
    }

    private func emptyText(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func classroomDescription(_ enrollment: StudentDashboardEnrollment) -> String {
        if let gradeLevel = enrollment.gradeLevel, !gradeLevel.isEmpty {
            return "\(enrollment.classroomName) · \(gradeLevel)"
        }
        return enrollment.classroomName
    }

    private func message(for failure: StudentDashboardFailure) -> LocalizedStringKey {
        switch failure {
        case .networkUnavailable:
            "Comprueba tu conexión e inténtalo de nuevo."
        case .rateLimited:
            "Se alcanzó el límite de solicitudes. Espera un momento e inténtalo de nuevo."
        case .secureStorage:
            "Por seguridad, no podemos confirmar el estado de la sesión. Inténtalo de nuevo más tarde."
        case .unauthorized:
            "Tu sesión ya no está disponible. Vuelve a iniciar sesión."
        case .institutionAccessDenied:
            "No tienes acceso académico a la institución seleccionada."
        case .invalidAcademicYear:
            "No se pudo cargar el año académico seleccionado."
        case .server, .unexpected:
            "Inténtalo de nuevo más tarde."
        }
    }

    private func weekdayName(_ dayOfWeek: Double) -> String {
        StudentDashboardFormatting.weekdayName(dayOfWeek, locale: locale)
    }

    private func formattedTime(_ rawValue: String) -> String {
        StudentDashboardFormatting.timeOrDateTime(rawValue, locale: locale, includeDate: false)
    }

    private func formattedDate(_ rawValue: String) -> String {
        StudentDashboardFormatting.dateOrDateTime(rawValue, locale: locale)
    }

    private func formattedNumber(_ rawValue: String) -> String {
        guard let value = Decimal(string: rawValue, locale: Locale(identifier: "en_US_POSIX")) else {
            return rawValue
        }
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 4
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? rawValue
    }

    private func scoreDescription(_ grade: StudentDashboardGrade) -> String {
        let score = grade.score.map(formattedNumber) ?? String(localized: "Sin publicar")
        guard let maxScore = grade.maxScore else { return score }
        return "\(score) / \(formattedNumber(maxScore))"
    }
}

#if DEBUG
#Preview("Dashboard · contenido ES · claro") {
    StudentAcademicPreviewHost(scenario: .content, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
    .environment(\.locale, Locale(identifier: "es"))
    .preferredColorScheme(.light)
}
#endif

#if DEBUG
#Preview("Dashboard · offline parcial EN · oscuro") {
    StudentAcademicPreviewHost(scenario: .offline, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Dashboard · sin matrícula") {
    StudentAcademicPreviewHost(scenario: .empty, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
}

#Preview("Dashboard · conexión requerida") {
    StudentAcademicPreviewHost(scenario: .unavailable, loadsDashboard: true) { models in
        StudentDashboardView(viewModel: models.dashboard, gradesViewModel: models.grades, attendanceViewModel: models.attendance, context: StudentAcademicPreviewFixtures.context, contextGeneration: UUID())
    }
}
#endif
