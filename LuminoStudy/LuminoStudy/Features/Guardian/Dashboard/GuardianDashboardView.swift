import SwiftUI

struct GuardianDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    let institutionName: String
    let state: GuardianDashboardState
    let onChangeChild: () -> Void
    let onRetry: () -> Void
    let onChangeInstitution: () -> Void
    let onChangeRole: () -> Void
    let onLogout: () -> Void
    var tasksState: GuardianContentState = .idle
    var eventsState: GuardianContentState = .idle
    var onOpenSubjects: () -> Void = {}
    var onOpenSchedule: () -> Void = {}
    var onOpenProgress: (GuardianProgressFeature) -> Void = { _ in }
    var onOpenContent: (GuardianContentFeature) -> Void = { _ in }
    var onOpenNotifications: () -> Void = {}
    var onOpenReports: () -> Void = {}
    var onOpenFinance: () -> Void = {}
    var onOpenMessages: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                BrandLogoView().frame(width: 88, height: 70).accessibilityHidden(true)
                Text("guardian_dashboard_title")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                    .accessibilityAddTraits(.isHeader)
                Text(institutionName)
                    .font(.headline)
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                dashboardContent
                Button(action: onOpenMessages) {
                    Label(locale.identifier.lowercased().hasPrefix("en") ? "Messages" : "Mensajes", systemImage: "bubble.left.and.bubble.right")
                }
                Button(action: onOpenFinance) {
                    Label(locale.identifier.lowercased().hasPrefix("en") ? "Finances" : "Finanzas", systemImage: "banknote")
                }
                Button(action: onOpenReports) {
                    Label(locale.identifier.lowercased().hasPrefix("en") ? "Published reports" : "Boletines publicados", systemImage: "doc.text")
                }
                ContextActionButton(
                    title: "guardian_change_child", systemImage: "person.2",
                    identifier: "guardianChangeChildButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme), action: onChangeChild
                )
                ContextActionButton(
                    title: "guardian_change_institution", systemImage: "building.2",
                    identifier: "guardianChangeInstitutionButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme), action: onChangeInstitution
                )
                ContextActionButton(
                    title: "guardian_change_role", systemImage: "person.crop.circle",
                    identifier: "guardianChangeRoleButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme), action: onChangeRole
                )
                ContextActionButton(
                    title: "guardian_sign_out", systemImage: "rectangle.portrait.and.arrow.right",
                    identifier: "guardianLogoutButton",
                    iconColor: LuminoColors.destructiveActionText(for: colorScheme), action: onLogout
                )
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityIdentifier("guardianDashboardScreen")
    }

    @ViewBuilder
    private var dashboardContent: some View {
        switch state {
        case .idle, .loading:
            VStack(spacing: 12) {
                ProgressView().tint(LuminoColors.loadingIndicator(for: colorScheme))
                Text("guardian_dashboard_loading")
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            }
            .frame(maxWidth: .infinity, minHeight: 160)
            .accessibilityIdentifier("guardianDashboardLoading")
        case let .content(dashboard):
            summary(dashboard)
        case let .empty(dashboard):
            VStack(alignment: .leading, spacing: 12) {
                studentCard(dashboard.student.displayName)
                Label("guardian_dashboard_empty", systemImage: "book.closed")
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            }
            .accessibilityIdentifier("guardianDashboardEmpty")
        case .connectionRequired:
            message(title: "guardian_connection_required_title", body: "guardian_connection_required_message", identifier: "guardianDashboardConnectionRequired")
        case .error:
            VStack(alignment: .leading, spacing: 12) {
                message(title: "guardian_dashboard_error_title", body: "guardian_dashboard_error_message", identifier: "guardianDashboardError")
                Button("guardian_retry", action: onRetry).buttonStyle(.borderedProminent).tint(LuminoColors.academicInteraction)
            }
        }
    }

    private var isEnglish: Bool { locale.identifier.lowercased().hasPrefix("en") }

    @ViewBuilder
    private var contentSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isEnglish ? "Tasks" : "Tareas").font(.headline)
            switch tasksState {
            case let .content(.tasks(response)):
                ForEach(Array(response.items.prefix(3))) { item in
                    VStack(alignment: .leading) {
                        Text(item.title).font(.subheadline.weight(.semibold))
                        Text(item.subjectName).font(.caption)
                    }
                }
            case .loading, .idle: ProgressView()
            case .empty: Text(isEnglish ? "No tasks" : "Sin tareas").font(.caption)
            default: Text(isEnglish ? "Tasks unavailable" : "Tareas no disponibles").font(.caption)
            }
            Text(isEnglish ? "Events" : "Eventos").font(.headline)
            switch eventsState {
            case let .content(.events(response)):
                ForEach(Array(response.items.prefix(3))) { item in
                    VStack(alignment: .leading) {
                        Text(item.title).font(.subheadline.weight(.semibold))
                        Text(StudentDashboardFormatting.dateOrDateTime(item.startsAt, locale: locale)).font(.caption)
                    }
                }
            case .loading, .idle: ProgressView()
            case .empty: Text(isEnglish ? "No events" : "Sin eventos").font(.caption)
            default: Text(isEnglish ? "Events unavailable" : "Eventos no disponibles").font(.caption)
            }
        }
    }

    private func summary(_ dashboard: GuardianMobileDashboard) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            studentCard(dashboard.student.displayName)
            if let subjects = dashboard.subjects, !subjects.isEmpty {
                Text(locale.identifier.lowercased().hasPrefix("en") ? "Subjects" : "Asignaturas").font(.headline)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(subjects) { subject in
                            Button(subject.name, action: onOpenSubjects).buttonStyle(.bordered)
                        }
                    }
                }
            }
            if let news = dashboard.news, !news.isEmpty {
                Text(locale.identifier.lowercased().hasPrefix("en") ? "News" : "Noticias").font(.headline)
                ForEach(news) { item in
                    VStack(alignment: .leading) {
                        Text(item.title).font(.subheadline.weight(.semibold))
                        Text(item.content).font(.caption)
                        if let date = item.publishedAt {
                            Text(StudentDashboardFormatting.dateOrDateTime(date, locale: locale)).font(.caption)
                        }
                    }
                }
            }
            contentSummary
            if let enrollment = dashboard.enrollment {
                VStack(alignment: .leading, spacing: 4) {
                    Text("guardian_dashboard_academic_context")
                        .font(.subheadline.weight(.semibold))
                    Text([enrollment.classroom.gradeLevel, enrollment.classroom.name, enrollment.academicYear.name]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
                ContextActionButton(
                    title: "guardian_subjects_title", systemImage: "books.vertical",
                    identifier: "guardianOpenSubjectsButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme), action: onOpenSubjects
                )
                ForEach(GuardianProgressFeature.allCases, id: \.self) { feature in
                    ContextActionButton(
                        title: LocalizedStringKey(feature.title), systemImage: feature.icon,
                        identifier: "guardianOpen-\(feature.rawValue)",
                        iconColor: LuminoColors.interactiveText(for: colorScheme), action: { onOpenProgress(feature) }
                    )
                }
                ContextActionButton(title: "guardian_notifications_title", systemImage: "bell",
                    identifier: "guardianOpenNotifications", iconColor: LuminoColors.interactiveText(for: colorScheme),
                    action: onOpenNotifications)
                ForEach(GuardianContentFeature.allCases, id: \.self) { feature in
                    ContextActionButton(title: LocalizedStringKey(feature.title), systemImage: feature.icon,
                        identifier: "guardianOpen-\(feature.rawValue)", iconColor: LuminoColors.interactiveText(for: colorScheme),
                        action: { onOpenContent(feature) })
                }
                ContextActionButton(
                    title: "guardian_schedule_title", systemImage: "calendar",
                    identifier: "guardianOpenScheduleButton",
                    iconColor: LuminoColors.interactiveText(for: colorScheme), action: onOpenSchedule
                )
            }
            if !dashboard.summary.isEmpty {
                Text("guardian_dashboard_progress")
                    .font(.headline)
                    .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                ForEach(dashboard.summary) { item in
                    HStack {
                        Text(item.period)
                        Spacer()
                        Text("\(item.weightedAverage)%")
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("guardianPeriod-\(item.periodID)")
                }
            } else {
                Text("guardian_dashboard_empty")
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            }
        }
    }

    private func studentCard(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("guardian_dashboard_selected_child")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            Text(name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private func message(title: LocalizedStringKey, body: LocalizedStringKey, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(body).foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier(identifier)
    }
}

#if DEBUG
#Preview("Guardian · dashboard · ES · claro") {
    GuardianDashboardView(
        institutionName: "Institución de ejemplo",
        state: .content(GuardianDashboardPreviewFixtures.dashboard),
        onChangeChild: {}, onRetry: {}, onChangeInstitution: {}, onChangeRole: {}, onLogout: {}
    )
    .environment(\.locale, Locale(identifier: "es"))
    .preferredColorScheme(.light)
}

#Preview("Guardian · dashboard · EN · oscuro") {
    GuardianDashboardView(
        institutionName: "Example institution",
        state: .content(GuardianDashboardPreviewFixtures.dashboard),
        onChangeChild: {}, onRetry: {}, onChangeInstitution: {}, onChangeRole: {}, onLogout: {}
    )
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Guardian · dashboard vacío") {
    GuardianDashboardView(
        institutionName: "Institución de ejemplo",
        state: .empty(GuardianDashboardPreviewFixtures.empty),
        onChangeChild: {}, onRetry: {}, onChangeInstitution: {}, onChangeRole: {}, onLogout: {}
    )
}

#Preview("Guardian · dashboard carga") {
    GuardianDashboardView(
        institutionName: "Institución de ejemplo", state: .loading,
        onChangeChild: {}, onRetry: {}, onChangeInstitution: {}, onChangeRole: {}, onLogout: {}
    )
}

#Preview("Guardian · dashboard conexión requerida") {
    GuardianDashboardView(
        institutionName: "Institución de ejemplo", state: .connectionRequired,
        onChangeChild: {}, onRetry: {}, onChangeInstitution: {}, onChangeRole: {}, onLogout: {}
    )
}

#Preview("Guardian · dashboard error") {
    GuardianDashboardView(
        institutionName: "Institución de ejemplo", state: .error,
        onChangeChild: {}, onRetry: {}, onChangeInstitution: {}, onChangeRole: {}, onLogout: {}
    )
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}
#endif
