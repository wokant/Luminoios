import SwiftUI
import Foundation

struct StudentDashboardContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @State private var debugRefreshTestTriggerVisible = true

    let dashboard: StudentDashboard
    let isEmptyEnrollment: Bool
    @ObservedObject var viewModel: StudentDashboardFeatureViewModel
    let gradesViewModel: StudentGradesViewModel
    let attendanceViewModel: StudentAttendanceViewModel
    let context: StudentDashboardContext
    let contextGeneration: UUID
    var onAttendanceDestinationChange: ((Bool) -> Void)? = nil
    var onAttendancePeriodSelectionChange: ((String) -> Void)? = nil

    var body: some View {
        Group {
            if isEmptyEnrollment {
                emptyEnrollmentState
            } else if dashboard.isPartialOfflineSnapshot {
                offlineDashboardContent
            } else {
                onlineDashboardContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme))
        .accessibilityIdentifier("studentDashboard")
    }

    private var onlineDashboardContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                StudentDashboardProfileHeader(profile: dashboard.student)
                if let updatedAt = dashboard.offlineSnapshotUpdatedAt {
                    DashboardSnapshotStatusBanner(updatedAt: updatedAt, isFresh: dashboard.offlineSnapshotIsFresh, isOffline: false)
                }
                debugRefreshControl
                academicModuleLinks
                StudentDashboardGradeSummarySection(summaries: dashboard.gradeSummaries)
                StudentDashboardSubjectsSection(subjects: dashboard.subjects)
                if !dashboard.news.isEmpty {
                    StudentDashboardSectionCard(title: locale.identifier.lowercased().hasPrefix("en") ? "News" : "Noticias", symbol: "newspaper", identifier: "studentDashboardNews") {
                        ForEach(dashboard.news) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline)
                                Text(item.content).font(.subheadline)
                                if let date = item.publishedAt {
                                    Text(StudentDashboardFormatting.dateOrDateTime(date, locale: locale)).font(.caption)
                                }
                            }
                        }
                    }
                }
                StudentDashboardScheduleSection(entries: dashboard.schedule)
                StudentDashboardTasksSection(tasks: dashboard.tasks)
                StudentDashboardEventsSection(events: dashboard.events)
                StudentDashboardGradesSection(grades: dashboard.grades)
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

    private var offlineDashboardContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                DashboardSnapshotStatusBanner(
                    updatedAt: dashboard.offlineSnapshotUpdatedAt,
                    isFresh: dashboard.offlineSnapshotIsFresh,
                    isOffline: true
                )
                if !dashboard.enrollments.isEmpty { StudentDashboardEnrollmentSection(enrollments: dashboard.enrollments) }
                if !dashboard.gradeSummaries.isEmpty { StudentDashboardGradeSummarySection(summaries: dashboard.gradeSummaries) }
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

    private var emptyEnrollmentState: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StudentDashboardProfileHeader(profile: dashboard.student)
                StudentDashboardMessageCard(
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

    private func offlineTasksSection(_ tasks: [StudentDashboardTask]) -> some View {
        StudentDashboardSectionCard(title: "Tareas y evaluaciones", symbol: "checkmark.square", identifier: "studentDashboardTasks") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(tasks.enumerated()), id: \.offset) { index, task in
                    if index > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(locale.identifier.lowercased().hasPrefix("en") ? "Academic task" : "Tarea académica").font(.headline)
                        if let dueAt = task.dueAt {
                            Label(StudentDashboardFormatting.dateOrDateTime(dueAt, locale: locale), systemImage: "calendar").font(.subheadline)
                        }
                        Text(locale.identifier.lowercased().hasPrefix("en") ? "Status: \(task.studentStatus)" : "Estado: \(task.studentStatus)")
                            .font(.caption).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        Text(task.academicPeriodName).font(.caption).foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                    }
                }
            }
        }
    }

    private func offlineEventsSection(_ events: [StudentDashboardEvent]) -> some View {
        StudentDashboardSectionCard(title: "Eventos", symbol: "calendar", identifier: "studentDashboardEvents") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                    if index > 0 { Divider() }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(locale.identifier.lowercased().hasPrefix("en") ? "Academic event" : "Evento académico").font(.headline)
                        Text("\(StudentDashboardFormatting.dateOrDateTime(event.startsAt, locale: locale)) – \(StudentDashboardFormatting.dateOrDateTime(event.endsAt, locale: locale))")
                            .font(.subheadline).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                    }
                }
            }
        }
    }

    private var offlineUnavailableSections: some View {
        StudentDashboardSectionCard(
            title: locale.identifier.lowercased().hasPrefix("en")
                ? "Information unavailable offline"
                : "Información no disponible sin conexión",
            symbol: "icloud.slash",
            identifier: "studentDashboardOfflineUnavailable"
        ) {
            Text(locale.identifier.lowercased().hasPrefix("en")
                 ? "Subjects, schedule and detailed grades are not part of this Dashboard snapshot. Open their modules when available."
                 : "Las asignaturas, el horario y el detalle de calificaciones no forman parte de este resumen. Consulta sus módulos cuando estén disponibles.")
                .font(.subheadline)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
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
}

struct StudentDashboardMessageCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(LuminoColors.controlBorder(for: colorScheme).opacity(0.35), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Dashboard · mensaje") {
    StudentDashboardMessageCard(title: "Conexión requerida", message: "Necesitas conexión a internet.", symbol: "wifi.exclamationmark")
}
#endif
