import SwiftUI
import Foundation

struct StudentDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @State private var debugRefreshTestTriggerVisible = true
    @ObservedObject var viewModel: StudentDashboardViewModel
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
                StudentGradesView(viewModel: viewModel, context: context)
            } label: {
                Label(locale.identifier.lowercased().hasPrefix("en") ? "View grades" : "Consultar calificaciones", systemImage: "checkmark.seal")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("studentDashboardOpenGrades")

            NavigationLink {
                StudentAttendanceView(
                    viewModel: viewModel,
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

struct StudentSubjectsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentDashboardViewModel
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
            await viewModel.loadSubjectDetail(context: context, assignmentId: selectedAssignmentId)
        }
        .task(id: context.schoolId) {
            await viewModel.loadSubjects(context: context)
        }
        .accessibilityIdentifier("studentSubjects")
    }

    @ViewBuilder
    private var subjectList: some View {
        switch viewModel.subjectsState {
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
                        VStack(alignment: .leading, spacing: 5) {
                            Text(subject.name).font(.headline).foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                            if !subject.teacherFirstName.isEmpty || !subject.teacherLastName.isEmpty {
                                Text("\(subject.teacherFirstName) \(subject.teacherLastName)")
                                    .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            }
                            Text("\(subject.classroomName) · \(subject.academicYearName)")
                                .font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                        }
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre los detalles académicos de esta asignatura")
                    .accessibilityIdentifier("studentSubject-\(subject.assignmentId)")
            }
            .listStyle(.insetGrouped)
            .refreshable { await viewModel.loadSubjects(context: context) }
            .scrollContentBackground(.hidden)
        case .failure(let failure):
            ContentUnavailableView(detailErrorTitle(failure), systemImage: "wifi.exclamationmark", description: Text("Comprueba tu conexión e inténtalo de nuevo."))
            Button("Reintentar") { Task { await viewModel.loadSubjects(context: context) } }
                .accessibilityIdentifier("studentSubjectsRetry")
        }
    }

    @ViewBuilder
    private func subjectDetail(assignmentId: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                selectedAssignmentId = nil
                viewModel.clearSubjectDetail()
            } label: {
                Label("Volver a asignaturas", systemImage: "chevron.left")
            }
            .accessibilityIdentifier("studentSubjectBack")

            switch viewModel.subjectDetailState {
            case .idle, .loading:
                ProgressView("Cargando información académica")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failure(let failure):
                ContentUnavailableView(detailErrorTitle(failure), systemImage: "wifi.exclamationmark", description: Text("Comprueba tu conexión e inténtalo de nuevo."))
                Button("Reintentar") {
                    Task { await viewModel.loadSubjectDetail(context: context, assignmentId: assignmentId) }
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

enum StudentDashboardFormatting {
    static func weekdayName(_ dayOfWeek: Double, locale: Locale) -> String {
        guard dayOfWeek.isFinite, dayOfWeek.rounded() == dayOfWeek,
              (1...7).contains(Int(dayOfWeek)) else {
            return unavailableWeekdayName(locale: locale)
        }
        var calendar = Calendar.current
        calendar.locale = locale
        let symbols = calendar.weekdaySymbols
        return symbols[Int(dayOfWeek) % symbols.count]
    }

    private static func unavailableWeekdayName(locale: Locale) -> String {
        let languageCode = locale.language.languageCode?.identifier == "en" ? "en" : "es"
        let fallback = languageCode == "en" ? "Day unavailable" : "Día no disponible"
        let appBundle = Bundle(for: StudentDashboardViewModel.self)

        guard let localizationPath = appBundle.path(forResource: languageCode, ofType: "lproj"),
              let localizationBundle = Bundle(path: localizationPath) else {
            return String(localized: "Day unavailable", bundle: appBundle, locale: locale)
        }

        return localizationBundle.localizedString(forKey: "Day unavailable", value: fallback, table: nil)
    }

    static func timeOrDateTime(
        _ rawValue: String,
        locale: Locale,
        includeDate: Bool = true,
        timeZone: TimeZone = .current
    ) -> String {
        if !includeDate {
            guard let date = parseWallClockTime(rawValue, timeZone: timeZone) else { return rawValue }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }

        guard let date = parseDate(rawValue) ?? parseLocalTime(rawValue) else { return rawValue }
        let style = Date.FormatStyle(
            date: .abbreviated,
            time: .shortened
        ).locale(locale)
        return date.formatted(style)
    }

    static func dateOrDateTime(_ rawValue: String, locale: Locale) -> String {
        guard let date = parseDate(rawValue) else { return rawValue }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }

    static func civilDate(_ rawValue: String, locale: Locale) -> String {
        let datePrefix = String(rawValue.prefix(10))
        guard datePrefix.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
            return rawValue
        }

        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.calendar = Calendar(identifier: .gregorian)
        parser.dateFormat = "yyyy-MM-dd"
        parser.isLenient = false
        guard let date = parser.date(from: datePrefix) else { return rawValue }

        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value)
    }

    private static func parseLocalTime(_ value: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = value.count == 5 ? "HH:mm" : "HH:mm:ss"
        guard let date = parser.date(from: value) else { return nil }
        return date
    }

    private static func parseWallClockTime(_ value: String, timeZone: TimeZone) -> Date? {
        // Schedule fields are institution-local clock readings; an ISO offset in
        // their wire representation must not shift the displayed class time.
        let pattern = #"^(?:[0-9]{4}-[0-9]{2}-[0-9]{2}[Tt])?([0-9]{2}:[0-9]{2}(?::[0-9]{2})?)(?:\.[0-9]+)?(?:[Zz]|[+-][0-9]{2}:?[0-9]{2})?$"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let timeRange = Range(match.range(at: 1), in: value) else {
            return nil
        }

        let time = String(value[timeRange])
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = timeZone
        parser.dateFormat = time.count == 5 ? "HH:mm" : "HH:mm:ss"
        parser.isLenient = false
        return parser.date(from: time)
    }
}

struct StudentScheduleView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @ObservedObject var viewModel: StudentDashboardViewModel
    let context: StudentDashboardContext
    @State private var selectedDay = Self.currentISOWeekday

    var body: some View {
        Group {
            switch viewModel.scheduleState {
            case .idle, .loading:
                ProgressView("Cargando horario")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .empty:
                ContentUnavailableView("Horario", systemImage: "calendar", description: Text("No hay horarios disponibles."))
            case .success(let entries):
                scheduleContent(entries)
            case .failure:
                VStack(spacing: 12) {
                    ContentUnavailableView("No se pudo cargar el horario", systemImage: "wifi.exclamationmark", description: Text("Comprueba tu conexión e inténtalo de nuevo."))
                    Button("Reintentar") { Task { await viewModel.loadSchedule(context: context) } }
                        .buttonStyle(.borderedProminent)
                        .tint(LuminoColors.academicInteraction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(LuminoColors.canvas(for: colorScheme))
        .safeAreaInset(edge: .top, spacing: 0) { OfflineSnapshotStatusBanner() }
        .task(id: context.schoolId) { await viewModel.loadSchedule(context: context) }
        .accessibilityIdentifier("studentSchedule")
    }

    private func scheduleContent(_ entries: [StudentDashboardScheduleEntry]) -> some View {
        let dayEntries = entries.filter { Int($0.dayOfWeek) == selectedDay }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Button("Día anterior", systemImage: "chevron.left") {
                        selectedDay = selectedDay == 1 ? 7 : selectedDay - 1
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Día anterior")
                    .accessibilityIdentifier("studentSchedulePreviousDay")
                    Text(StudentDashboardFormatting.weekdayName(Double(selectedDay), locale: locale))
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                    Button("Día siguiente", systemImage: "chevron.right") {
                        selectedDay = selectedDay == 7 ? 1 : selectedDay + 1
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Día siguiente")
                    .accessibilityIdentifier("studentScheduleNextDay")
                }
                .buttonStyle(.bordered)
                if dayEntries.isEmpty {
                    ContentUnavailableView("No hay clases programadas para este día.", systemImage: "calendar")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(dayEntries.enumerated()), id: \.offset) { index, entry in
                            if index > 0 { Divider().padding(.vertical, 12) }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(StudentDashboardFormatting.timeOrDateTime(entry.startsAt, locale: locale, includeDate: false)) – \(StudentDashboardFormatting.timeOrDateTime(entry.endsAt, locale: locale, includeDate: false))")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                Text(entry.subjectName).font(.headline).fixedSize(horizontal: false, vertical: true)
                                if !entry.teacherFirstName.isEmpty || !entry.teacherLastName.isEmpty {
                                    Text("\(entry.teacherFirstName) \(entry.teacherLastName)")
                                        .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                }
                                if let room = entry.room, !room.isEmpty {
                                    Label(room, systemImage: "mappin.and.ellipse")
                                        .font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await viewModel.loadSchedule(context: context) }
    }

    private static var currentISOWeekday: Int {
        let weekday = Calendar.current.component(.weekday, from: .now)
        return weekday == 1 ? 7 : weekday - 1
    }
}

private struct OfflineSnapshotStatusBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @State private var showsOfflineStatus = false

    var body: some View {
        Group {
            if showsOfflineStatus {
                VStack(alignment: .leading, spacing: 4) {
                    Label(localized("Consulta sin conexión", "Offline access"), systemImage: "checkmark.icloud")
                        .labelStyle(.titleAndIcon)
                    if let validatedAt = OfflinePersistenceRuntime.offlineAuthorizationValidatedAt {
                        HStack(spacing: 4) {
                            Text(localized("Acceso validado", "Access verified"))
                            Text(validatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                        }
                    }
                    if let isFresh = OfflinePersistenceRuntime.lastSnapshotReadIsFresh {
                        Text(isFresh
                            ? localized("Información actualizada", "Information is up to date")
                            : localized("Información desactualizada", "Information may be out of date"))
                    }
                    if let updatedAt = OfflinePersistenceRuntime.lastSnapshotReadAt {
                        HStack(spacing: 4) {
                            Text(localized("Última actualización", "Last updated"))
                            Text(updatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                        }
                    }
#if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant") {
                        Button(localized("Reanudar conexión de prueba", "Resume test connection")) {
                            Task { @MainActor in
                                await OfflinePersistenceRuntime.connectivityRestored()
                                NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
                            }
                        }
                    }
#endif
                }
                .font(.caption)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(LuminoColors.surface(for: colorScheme))
                .accessibilityIdentifier("offlineSnapshotStatus")
            }
        }
        .onAppear(perform: refreshOfflineStatus)
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityLost)) { _ in
            refreshOfflineStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineSnapshotStatusChanged)) { _ in
            refreshOfflineStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineAuthorizationRequired)) { _ in
            refreshOfflineStatus()
        }
    }

    private func refreshOfflineStatus() {
        showsOfflineStatus = OfflinePersistenceRuntime.isOfflineSession
            || OfflinePersistenceRuntime.lastSnapshotReadWasOffline
    }

    private func localized(_ spanish: String, _ english: String) -> String {
        locale.identifier.lowercased().hasPrefix("en") ? english : spanish
    }
}

private struct DashboardSnapshotStatusBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale

    let updatedAt: Date?
    let isFresh: Bool?
    let isOffline: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(statusText)
                    .accessibilityIdentifier("dashboardOfflineSnapshotStatus")
            } icon: {
                Image(systemName: isOffline ? "icloud.slash" : "checkmark.icloud")
            }
            if let updatedAt {
                HStack(spacing: 4) {
                    Text(locale.identifier.lowercased().hasPrefix("en") ? "Last updated" : "Última actualización")
                    Text(updatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                }
            }
#if DEBUG
            if isOffline,
               ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant") {
                Button(locale.identifier.lowercased().hasPrefix("en") ? "Resume test connection" : "Reanudar conexión de prueba") {
                    Task { @MainActor in
                        await OfflinePersistenceRuntime.connectivityRestored()
                        NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
                    }
                }
                .accessibilityIdentifier("dashboardOfflineTestReconnect")
            }
#endif
        }
        .font(.caption)
        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(LuminoColors.surface(for: colorScheme))
    }

    private var statusText: String {
        let isEnglish = locale.identifier.lowercased().hasPrefix("en")
        if isOffline {
            if isFresh == false { return isEnglish ? "Stored information · stale" : "Información almacenada · desactualizada" }
            return isEnglish ? "Stored information · offline" : "Información almacenada · sin conexión"
        }
        return isEnglish ? "Saved for offline use" : "Guardado para consulta sin conexión"
    }
}

#if DEBUG
enum StudentDashboardRefreshTestMarker {
    static func recordIfEnabled(stage: String) async {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains("--lumino-test-refresh-handler-marker"),
              ["handler", "view-model", "repository"].contains(stage),
              let endpoint = process.environment["LUMINO_MOBILE_TEST_REFRESH_HANDLER_URL"],
              let url = URL(string: endpoint), url.scheme == "http", url.host == "127.0.0.1" else {
            return
        }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = url.port
        components.path = "/refresh-\(stage)"
        guard let markerURL = components.url else { return }
        var request = URLRequest(url: markerURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 2
        _ = try? await URLSession.shared.data(for: request)
    }
}
#endif
