import SwiftUI

private struct PortalTab: Hashable, Identifiable {
    let title: String
    let symbol: String

    var id: String { title }
}

struct PortalShellView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var router: AppRouter
    @ObservedObject var studentAcademicViewModels: StudentAcademicViewModels
    @State private var selectedTab: String = ""
    @State private var showsLogoutAllConfirmation = false
    @State private var isGradesDestinationActive = false
    @State private var selectedGradesPeriodID = ""
    @State private var isAttendanceDestinationActive = false
    @State private var selectedAttendancePeriodID = ""

    private var context: PortalContext? { router.activeContext }
    private var institution: AuthorizedInstitutionContext? { router.selectedInstitution }

    var body: some View {
        Group {
            if router.requiresOnlineRevalidation {
                onlineAuthorizationRequiredView
            } else if let context, institution != nil || router.isOfflinePortal {
                TabView(selection: $selectedTab) {
                    ForEach(tabs(for: context.role), id: \.title) { tab in
                        PortalTabNavigationStack(
                            tab: tab,
                            role: context.role,
                            contextGeneration: router.contextGeneration,
                            router: router,
                            studentAcademicViewModels: studentAcademicViewModels,
                            isGradesDestinationActive: $isGradesDestinationActive,
                            selectedGradesPeriodID: $selectedGradesPeriodID,
                            isAttendanceDestinationActive: $isAttendanceDestinationActive,
                            selectedAttendancePeriodID: $selectedAttendancePeriodID,
                            onRequestLogoutAll: { showsLogoutAllConfirmation = true }
                        )
                        .tabItem { Label(LocalizedStringKey(tab.title), systemImage: tab.symbol) }
                        .tag(tab.title)
                    }
                }
                .tint(LuminoColors.academicInteraction)
                .onAppear {
                    if selectedTab.isEmpty {
                        selectedTab = router.isOfflinePortal ? "Asignaturas" : (tabs(for: context.role).first?.title ?? "")
                    }
                }
            } else {
                ContentUnavailableView(
                    "Contexto no disponible",
                    systemImage: "person.crop.circle.badge.exclamationmark",
                    description: Text("Vuelve a seleccionar una institución y un perfil autorizados.")
                )
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            }
        }
        .id(router.contextGeneration)
        .accessibilityIdentifier("portalShell-\(context?.role.rawValue ?? "none")")
        .onChange(of: router.contextGeneration) {
            selectedTab = router.isOfflinePortal
                ? "Asignaturas"
                : (context.flatMap { tabs(for: $0.role).first?.title } ?? "")
            isGradesDestinationActive = false
            selectedGradesPeriodID = ""
            isAttendanceDestinationActive = false
            selectedAttendancePeriodID = ""
            studentAcademicViewModels.clear()
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityRestored)) { _ in
            Task {
                guard await router.revalidateOfflineSessionAfterConnectivity(),
                      let context = router.activeContext,
                      context.role == .student else { return }
                await reloadVisibleModule(context: context)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityLost)) { _ in
            Task {
                guard OfflinePersistenceRuntime.isOfflineSession,
                      let context = router.activeContext,
                      context.role == .student else { return }
                await reloadVisibleModule(context: context)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineAuthorizationRequired)) { _ in
            studentAcademicViewModels.clear()
            router.offlineAuthorizationExpired()
            NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
        }
        .onChange(of: studentAcademicViewModels.sessionExpired) { _, expired in
            guard expired else { return }
            router.sessionExpiredFromPortal()
        }
        .alert("Cerrar todas las sesiones", isPresented: $showsLogoutAllConfirmation) {
            Button("Cancelar", role: .cancel) { }
            Button("Cerrar todas las sesiones", role: .destructive) {
                router.logoutAll()
            }
            .accessibilityIdentifier("confirmLogoutAllButton")
        } message: {
            Text("Se cerrará la sesión en este dispositivo. Los tokens de acceso vigentes pueden continuar hasta expirar.")
        }
        .overlay(alignment: .top) {
            logoutFailureBanner
        }
        .task(id: router.contextGeneration) {
            guard !router.requiresOnlineRevalidation,
                  let context = router.activeContext,
                  context.role == .student else {
                studentAcademicViewModels.clear()
                return
            }
            await studentAcademicViewModels.dashboard.load(
                context: StudentDashboardContext(schoolId: context.schoolID, offlineSelectionHint: context)
            )
        }
    }

    private var onlineAuthorizationRequiredView: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                .accessibilityHidden(true)
            Text("Necesitas conexión a internet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .accessibilityAddTraits(.isHeader)
            Text("Para proteger tu información académica, necesitamos verificar nuevamente tu acceso")
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .multilineTextAlignment(.center)
            Button("Reintentar conexión") {
                NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("offlineAuthorizationRetryButton")
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityIdentifier("offlineAuthorizationRequired")
    }

    @MainActor
    private func reloadVisibleModule(context: PortalContext) async {
        let dashboardContext = StudentDashboardContext(
            schoolId: context.schoolID,
            offlineSelectionHint: context
        )
        if isAttendanceDestinationActive {
            await studentAcademicViewModels.attendance.load(
                context: dashboardContext,
                filters: StudentAttendanceFilters(
                    academicPeriodId: selectedAttendancePeriodID.isEmpty ? nil : selectedAttendancePeriodID
                )
            )
            return
        }
        switch selectedTab {
        case "Asignaturas":
            await studentAcademicViewModels.subjects.load(context: dashboardContext)
        case "Horario":
            await studentAcademicViewModels.schedule.load(context: dashboardContext)
        case "Más" where isGradesDestinationActive:
            await studentAcademicViewModels.grades.load(
                context: dashboardContext,
                academicPeriodId: selectedGradesPeriodID.isEmpty ? nil : selectedGradesPeriodID
            )
        case "Inicio":
            await studentAcademicViewModels.dashboard.load(context: dashboardContext)
        default:
            break
        }
    }

    private func tabs(for role: MobileRole) -> [PortalTab] {
        switch role {
        case .student:
            [
                PortalTab(title: "Inicio", symbol: "house"),
                PortalTab(title: "Horario", symbol: "calendar"),
                PortalTab(title: "Asignaturas", symbol: "books.vertical"),
                PortalTab(title: "Tareas", symbol: "checkmark.square"),
                PortalTab(title: "Más", symbol: "ellipsis")
            ]
        case .guardian:
            [
                PortalTab(title: "Inicio", symbol: "house"),
                PortalTab(title: "Horarios", symbol: "calendar"),
                PortalTab(title: "Calificaciones", symbol: "chart.bar"),
                PortalTab(title: "Asistencia", symbol: "person.text.rectangle"),
                PortalTab(title: "Más", symbol: "ellipsis")
            ]
        case .teacher:
            [
                PortalTab(title: "Inicio", symbol: "house"),
                PortalTab(title: "Asignaturas", symbol: "books.vertical"),
                PortalTab(title: "Calificaciones", symbol: "chart.bar"),
                PortalTab(title: "Asistencia", symbol: "person.text.rectangle"),
                PortalTab(title: "Más", symbol: "ellipsis")
            ]
        }
    }

    @ViewBuilder
    private var logoutFailureBanner: some View {
        if let message = router.logoutFailureMessage {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(LuminoColors.dangerText)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(message))
                        .font(.subheadline)
                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("logoutFailureMessage")
                    Spacer(minLength: 0)
                    Button {
                        router.dismissLogoutFailure()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cerrar aviso")
                    .accessibilityIdentifier("dismissLogoutFailureButton")
                }
                Button {
                    router.retryFailedSessionEnding()
                } label: {
                    Label("Reintentar cierre", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("retryLogoutFailureButton")
            }
            .padding(16)
            .frame(maxWidth: 520, alignment: .leading)
            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("logoutFailureBanner")
        }
    }
}

private struct PortalTabNavigationStack: View {
    @Environment(\.colorScheme) private var colorScheme
    let tab: PortalTab
    let role: MobileRole
    let contextGeneration: UUID
    @ObservedObject private var router: AppRouter
    @ObservedObject private var studentAcademicViewModels: StudentAcademicViewModels
    @Binding var isGradesDestinationActive: Bool
    @Binding var selectedGradesPeriodID: String
    @Binding var isAttendanceDestinationActive: Bool
    @Binding var selectedAttendancePeriodID: String
    let onRequestLogoutAll: () -> Void
    @State private var path: [PortalDestination] = []

    init(
        tab: PortalTab,
        role: MobileRole,
        contextGeneration: UUID,
        router: AppRouter,
        studentAcademicViewModels: StudentAcademicViewModels,
        isGradesDestinationActive: Binding<Bool>,
        selectedGradesPeriodID: Binding<String>,
        isAttendanceDestinationActive: Binding<Bool>,
        selectedAttendancePeriodID: Binding<String>,
        onRequestLogoutAll: @escaping () -> Void
    ) {
        self.tab = tab
        self.role = role
        self.contextGeneration = contextGeneration
        self.onRequestLogoutAll = onRequestLogoutAll
        _isGradesDestinationActive = isGradesDestinationActive
        _selectedGradesPeriodID = selectedGradesPeriodID
        _isAttendanceDestinationActive = isAttendanceDestinationActive
        _selectedAttendancePeriodID = selectedAttendancePeriodID
        _router = ObservedObject(wrappedValue: router)
        _studentAcademicViewModels = ObservedObject(wrappedValue: studentAcademicViewModels)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if role == .student, tab.title == "Inicio", let context = router.activeContext {
                    StudentDashboardView(
                        viewModel: studentAcademicViewModels.dashboard,
                        gradesViewModel: studentAcademicViewModels.grades,
                        attendanceViewModel: studentAcademicViewModels.attendance,
                        context: StudentDashboardContext(schoolId: context.schoolID, offlineSelectionHint: context),
                        contextGeneration: contextGeneration,
                        onAttendanceDestinationChange: { isAttendanceDestinationActive = $0 },
                        onAttendancePeriodSelectionChange: { selectedAttendancePeriodID = $0 }
                    )
                } else if role == .student, tab.title == "Asignaturas", let context = router.activeContext {
                    StudentSubjectsView(
                        viewModel: studentAcademicViewModels.subjects,
                        context: StudentDashboardContext(schoolId: context.schoolID, offlineSelectionHint: context)
                    )
                } else if role == .student, tab.title == "Horario", let context = router.activeContext {
                    StudentScheduleView(
                        viewModel: studentAcademicViewModels.schedule,
                        context: StudentDashboardContext(schoolId: context.schoolID, offlineSelectionHint: context)
                    )
                } else if role == .student, tab.title == "Tareas", let context = router.activeContext {
                    StudentTasksView(viewModel: studentAcademicViewModels.tasks,
                        scope: StudentTasksScope(profileID: context.profileID, schoolID: context.schoolID, generation: contextGeneration),
                        online: !router.isOfflinePortal && !router.requiresOnlineRevalidation)
                } else if tab.title == "Más" {
                    moreDestinations
                } else {
                    PortalModulePlaceholderView(title: tab.title, role: role)
                }
            }
            .navigationTitle(Text(LocalizedStringKey(tab.title)))
            .navigationBarTitleDisplayMode(.large)
            .toolbar { contextToolbar }
            .navigationDestination(for: PortalDestination.self) { destination in
                if destination == .grades, role == .student, let context = router.activeContext {
                    StudentGradesView(
                        viewModel: studentAcademicViewModels.grades,
                        context: StudentDashboardContext(
                            schoolId: context.schoolID,
                            offlineSelectionHint: context
                        ),
                        reportUserID: router.snapshot?.profile.id,
                        onPeriodSelectionChange: { selectedGradesPeriodID = $0 }
                    )
                    .onAppear { isGradesDestinationActive = true }
                    .onDisappear { isGradesDestinationActive = false }
                    .toolbar { contextToolbar }
                } else if destination == .messages, role == .student, let context = router.activeContext, !router.isOfflinePortal {
                    MessagingScreen(role: .student, school: context.schoolID, user: router.snapshot?.profile.id ?? "")
                } else if destination == .attendance, role == .student, let context = router.activeContext {
                    StudentAttendanceView(
                        viewModel: studentAcademicViewModels.attendance,
                        context: StudentDashboardContext(
                            schoolId: context.schoolID,
                            offlineSelectionHint: context
                        ),
                        contextGeneration: contextGeneration,
                        onDestinationChange: { isAttendanceDestinationActive = $0 },
                        onPeriodSelectionChange: { selectedAttendancePeriodID = $0 }
                    )
                    .toolbar { contextToolbar }
                } else {
                    PortalModulePlaceholderView(title: destination.rawValue, role: role)
                        .navigationTitle(Text(LocalizedStringKey(destination.rawValue)))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { contextToolbar }
                }
            }
        }
        .id(contextGeneration)
    }

    private var contextToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !router.isOfflinePortal {
                Section("Contexto") {
                    Button("Cambiar institución", systemImage: "building.2") {
                        router.showInstitutionSelection()
                    }
                    .tint(LuminoColors.secondaryActionText(for: colorScheme))
                    Button("Cambiar perfil", systemImage: "person.crop.circle") {
                        router.showRoleSelection()
                    }
                    .tint(LuminoColors.secondaryActionText(for: colorScheme))
                }
                }
                Section("Sesión") {
                    Button("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        router.logout()
                    }
                    .tint(LuminoColors.destructiveActionText(for: colorScheme))
                    if !router.isOfflinePortal {
                        Button("Cerrar todas las sesiones", systemImage: "rectangle.stack.badge.person.crop", role: .destructive) {
                            onRequestLogoutAll()
                        }
                        .tint(LuminoColors.destructiveActionText(for: colorScheme))
                        .accessibilityIdentifier("logoutAllButton")
                    }
                }
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.title3)
                    .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
            }
            .accessibilityLabel("Acciones de contexto: cambiar institución, perfil o cerrar sesión")
            .accessibilityIdentifier("portalContextMenu")
        }
    }

    private var moreDestinations: some View {
        List(moreItems(for: role), id: \.self) { destination in
            NavigationLink(value: destination) {
                Label(LocalizedStringKey(destination.rawValue), systemImage: symbol(for: destination))
                    .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
            }
            .accessibilityIdentifier("portalDestination-\(destination.rawValue)")
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(LuminoColors.canvas(for: colorScheme))
    }

    private func moreItems(for role: MobileRole) -> [PortalDestination] {
        switch role {
        case .student:
            [.grades, .bulletins, .attendance, .messages, .notifications, .events, .profile, .settings]
        case .guardian:
            [.subjects, .tasks, .bulletins, .messages, .events, .news, .notifications, .finance, .enrollment, .documents, .profile, .settings]
        case .teacher:
            [.schedule, .messages, .notifications, .reports, .events, .adjustments]
        }
    }

    private func symbol(for destination: PortalDestination) -> String {
        switch destination {
        case .schedule: "calendar"
        case .subjects: "books.vertical"
        case .tasks: "checkmark.square"
        case .grades: "chart.bar"
        case .bulletins: "doc.text"
        case .attendance: "person.text.rectangle"
        case .messages: "bubble.left.and.bubble.right"
        case .notifications: "bell"
        case .events: "calendar.badge.clock"
        case .news: "newspaper"
        case .finance: "creditcard"
        case .enrollment: "person.crop.rectangle.stack"
        case .documents: "folder"
        case .profile: "person.crop.circle"
        case .settings, .adjustments: "gearshape"
        case .reports: "chart.bar.doc.horizontal"
        }
    }

}

private struct PortalModulePlaceholderView: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let role: MobileRole

    var body: some View {
        ContentUnavailableView {
            Label(LocalizedStringKey(title), systemImage: "square.grid.2x2")
        } description: {
            Text("La navegación está preparada para este portal académico. El contenido se integrará en fases posteriores.")
        }
        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        .background(LuminoColors.canvas(for: colorScheme))
        .accessibilityIdentifier("portalPlaceholder-\(role.rawValue)-\(title)")
    }
}
