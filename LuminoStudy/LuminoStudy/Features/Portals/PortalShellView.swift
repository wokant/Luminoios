import SwiftUI

private struct PortalTab: Hashable, Identifiable {
    let title: String
    let symbol: String

    var id: String { title }
}

struct PortalShellView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var router: AppRouter
    @State private var selectedTab: String = ""
    @State private var showsLogoutAllConfirmation = false

    private var context: PortalContext? { router.activeContext }
    private var institution: AuthorizedInstitutionContext? { router.selectedInstitution }

    var body: some View {
        Group {
            if let context, let institution {
                TabView(selection: $selectedTab) {
                    ForEach(tabs(for: context.role), id: \.title) { tab in
                        PortalTabNavigationStack(
                            tab: tab,
                            role: context.role,
                            institutionName: institution.school.name,
                            contextGeneration: router.contextGeneration,
                            router: router,
                            onRequestLogoutAll: { showsLogoutAllConfirmation = true }
                        )
                        .tabItem { Label(tab.title, systemImage: tab.symbol) }
                        .tag(tab.title)
                    }
                }
                .tint(LuminoColors.academicInteraction)
                .onAppear {
                    if selectedTab.isEmpty { selectedTab = tabs(for: context.role).first?.title ?? "" }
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
            selectedTab = context.flatMap { tabs(for: $0.role).first?.title } ?? ""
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
                    Text(message)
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
    let institutionName: String
    let contextGeneration: UUID
    @ObservedObject private var router: AppRouter
    let onRequestLogoutAll: () -> Void
    @State private var path: [PortalDestination] = []

    init(
        tab: PortalTab,
        role: MobileRole,
        institutionName: String,
        contextGeneration: UUID,
        router: AppRouter,
        onRequestLogoutAll: @escaping () -> Void
    ) {
        self.tab = tab
        self.role = role
        self.institutionName = institutionName
        self.contextGeneration = contextGeneration
        self.onRequestLogoutAll = onRequestLogoutAll
        _router = ObservedObject(wrappedValue: router)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if tab.title == "Más" {
                    moreDestinations
                } else {
                    PortalModulePlaceholderView(title: tab.title, role: role)
                }
            }
            .navigationTitle(tab.title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar { contextToolbar }
            .navigationDestination(for: PortalDestination.self) { destination in
                PortalModulePlaceholderView(title: destination.rawValue, role: role)
                    .navigationTitle(destination.rawValue)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { contextToolbar }
            }
        }
        .id(contextGeneration)
    }

    private var contextToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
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
                Section("Sesión") {
                    Button("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        router.logout()
                    }
                    .tint(LuminoColors.destructiveActionText(for: colorScheme))
                    Button("Cerrar todas las sesiones", systemImage: "rectangle.stack.badge.person.crop", role: .destructive) {
                        onRequestLogoutAll()
                    }
                    .tint(LuminoColors.destructiveActionText(for: colorScheme))
                    .accessibilityIdentifier("logoutAllButton")
                }
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.title3)
                    .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
            }
            .accessibilityLabel("Acciones de \(institutionName): cambiar institución, perfil o cerrar sesión")
            .accessibilityIdentifier("portalContextMenu")
        }
    }

    private var moreDestinations: some View {
        List(moreItems(for: role), id: \.self) { destination in
            NavigationLink(value: destination) {
                Label(destination.rawValue, systemImage: symbol(for: destination))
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
            Label(title, systemImage: "square.grid.2x2")
        } description: {
            Text("La navegación está preparada para el portal de \(role.displayName.lowercased()). El contenido académico se integrará en fases posteriores.")
        }
        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        .background(LuminoColors.canvas(for: colorScheme))
        .accessibilityIdentifier("portalPlaceholder-\(role.rawValue)-\(title)")
    }
}
