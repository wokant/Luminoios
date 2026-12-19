import SwiftUI

struct TeacherContextSelectionView: View {
    @ObservedObject var router: AppRouter
    @ObservedObject var viewModel: TeacherContextSelectionViewModel
    @ObservedObject var attendanceViewModel: TeacherAttendanceViewModel
    @ObservedObject var tasksViewModel: TeacherTasksViewModel
    @ObservedObject var gradesViewModel: TeacherGradesViewModel
    @ObservedObject var academicViewModel: TeacherStudentsScheduleViewModel
    @State private var showsMessages = false
    @State private var showsTasks = false
    @State private var showsGrades = false
    @State private var showsAttendance = false
    @State private var academicPage: TeacherAcademicPage?
    @State private var confirmsLogoutAll = false
    @StateObject private var dashboard = TeacherDashboardViewModel()

    private var selectionKey: String {
        "\(router.snapshot?.profile.id ?? "")|\(router.activeContext?.schoolID ?? "")|\(router.contextGeneration)|\(router.isOfflinePortal)|\(router.requiresOnlineRevalidation)"
    }

    var body: some View {
        Group {
            if let message = router.logoutFailureMessage {
                VStack {
                    Text(LocalizedStringKey(message))
                    Button("Reintentar cierre", action: router.retryFailedSessionEnding)
                    Button("Cerrar aviso", action: router.dismissLogoutFailure)
                }
                .accessibilityIdentifier("logoutFailureBanner")
            }
            if router.isOfflinePortal || router.requiresOnlineRevalidation {
                Text("Se requiere conexión para acceder al portal docente.")
            } else {
                selectionContent(viewModel.visibleState(
                    profileID: router.snapshot?.profile.id,
                    schoolID: router.activeContext?.schoolID,
                    contextGeneration: router.contextGeneration
                ))
            }
        }
        .toolbar {
            if !router.isOfflinePortal && !router.requiresOnlineRevalidation {
                Button { showsMessages = true } label: { Label("Mensajes", systemImage: "bubble.left.and.bubble.right") }
            }
        }
        .navigationDestination(isPresented: $showsMessages) {
            MessagingScreen(role: .teacher, school: router.activeContext?.schoolID ?? "", user: router.snapshot?.profile.id ?? "")
        }
        .navigationDestination(isPresented: $showsAttendance) {
            if case let .content(assignments, selectedID) = viewModel.visibleState(
                profileID: router.snapshot?.profile.id, schoolID: router.activeContext?.schoolID,
                contextGeneration: router.contextGeneration
            ), let assignment = assignments.first(where: { $0.id == selectedID }),
               let profileID = router.snapshot?.profile.id, let context = router.activeContext,
               context.role == .teacher, !router.isOfflinePortal, !router.requiresOnlineRevalidation {
                TeacherAttendanceView(viewModel: attendanceViewModel, scope: .init(
                    profileID: profileID, schoolID: context.schoolID, assignmentID: assignment.id,
                    generation: router.contextGeneration))
            } else {
                Text("Se requiere conexión para acceder al portal docente.")
            }
        }
        .navigationDestination(isPresented: $showsTasks) {
            if case let .content(assignments, selectedID) = viewModel.visibleState(
                profileID: router.snapshot?.profile.id, schoolID: router.activeContext?.schoolID,
                contextGeneration: router.contextGeneration
            ), let assignment = assignments.first(where: { $0.id == selectedID }),
               let profileID = router.snapshot?.profile.id, let context = router.activeContext,
               context.role == .teacher, !router.isOfflinePortal, !router.requiresOnlineRevalidation {
                TeacherTasksView(viewModel: tasksViewModel, scope: .init(
                    profileID: profileID, schoolID: context.schoolID, assignmentID: assignment.id,
                    generation: router.contextGeneration))
            } else { Text("Se requiere conexión para acceder al portal docente.") }
        }
        .navigationDestination(isPresented: $showsGrades) {
            if case let .content(assignments, selectedID) = viewModel.visibleState(
                profileID: router.snapshot?.profile.id, schoolID: router.activeContext?.schoolID,
                contextGeneration: router.contextGeneration
            ), let assignment = assignments.first(where: { $0.id == selectedID }),
               let profileID = router.snapshot?.profile.id, let context = router.activeContext,
               context.role == .teacher, !router.isOfflinePortal, !router.requiresOnlineRevalidation {
                TeacherGradesView(viewModel: gradesViewModel, scope: .init(
                    profileID: profileID, schoolID: context.schoolID, assignmentID: assignment.id,
                    generation: router.contextGeneration))
            } else {
                Text("Se requiere conexión para acceder al portal docente.")
            }
        }
        .navigationDestination(item: $academicPage) { page in
            if case let .content(assignments, selectedID) = viewModel.visibleState(
                profileID: router.snapshot?.profile.id, schoolID: router.activeContext?.schoolID,
                contextGeneration: router.contextGeneration
            ), let assignment = assignments.first(where: { $0.id == selectedID }),
               let profileID = router.snapshot?.profile.id, let context = router.activeContext,
               context.role == .teacher, !router.isOfflinePortal, !router.requiresOnlineRevalidation {
                TeacherAcademicView(
                    viewModel: academicViewModel, assignment: assignment,
                    scope: .init(profileID: profileID, schoolID: context.schoolID, assignmentID: assignment.id,
                                 generation: router.contextGeneration, page: page)
                )
            } else {
                Text("Se requiere conexión para acceder al portal docente.")
            }
        }
        .onChange(of: router.contextGeneration) {
            academicPage = nil
            showsTasks = false
            tasksViewModel.clear()
            showsGrades = false
            showsAttendance = false
            attendanceViewModel.clear()
            academicViewModel.clear()
            gradesViewModel.clear()
        }
        .navigationTitle("Contexto docente")
        .accessibilityIdentifier("teacherContextSelection")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Cambiar institución", action: router.showInstitutionSelection)
                    Button("Cambiar rol", action: router.showRoleSelection)
                    Button("Cerrar sesión", action: router.logout)
                    Button("Cerrar todas las sesiones") { confirmsLogoutAll = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Opciones de contexto")
                }
                .accessibilityIdentifier("portalContextMenu")
            }
        }
        .alert("Cerrar todas las sesiones", isPresented: $confirmsLogoutAll) {
            Button("Cancelar", role: .cancel) {}
            Button("Cerrar todas las sesiones", role: .destructive, action: router.logoutAll)
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityRestored)) { _ in
            guard let context = router.activeContext, context.role == .teacher,
                  let profileID = router.snapshot?.profile.id,
                  !router.isOfflinePortal, !router.requiresOnlineRevalidation else { return }
            viewModel.load(profileID: profileID, schoolID: context.schoolID, contextGeneration: router.contextGeneration)
        }
        .task(id: selectionKey) {
            guard let context = router.activeContext, context.role == .teacher,
                  let profileID = router.snapshot?.profile.id,
                  !router.isOfflinePortal, !router.requiresOnlineRevalidation else {
                viewModel.clear()
                return
            }
            if case .content = viewModel.visibleState(
                profileID: profileID, schoolID: context.schoolID, contextGeneration: router.contextGeneration
            ) {
                return
            }
            viewModel.load(profileID: profileID, schoolID: context.schoolID, contextGeneration: router.contextGeneration)
        }
    }

    @ViewBuilder
    private func selectionContent(_ state: TeacherContextSelectionState) -> some View {
        switch state {
        case .loading:
            ProgressView("Cargando información académica")
        case .empty:
            ContentUnavailableView("Sin asignaciones docentes", systemImage: "book.closed")
        case .connectionRequired:
            message("Se requiere conexión para acceder al portal docente.")
        case .error:
            message("No se pudo cargar el contexto docente.")
        case let .content(assignments, selectedID):
            if let assignment = assignments.first(where: { $0.id == selectedID }) {
                if let content = dashboard.content(selectedID: assignment.id, assignments: assignments) {
                    TeacherDashboardView(
                        content: content,
                        onSelect: { id in
                            if let authorized = dashboard.authorizedSelection(id, in: content) {
                                academicViewModel.clear()
                                tasksViewModel.clear()
                                gradesViewModel.clear()
                                attendanceViewModel.clear()
                                viewModel.select(authorized)
                            }
                        },
                        onChangeAssignment: {
                            academicViewModel.clear()
                            tasksViewModel.clear()
                            gradesViewModel.clear()
                            attendanceViewModel.clear()
                            viewModel.clearSelection()
                        },
                        onOpen: { academicPage = $0 },
                        onTasks: { showsTasks = true },
                        onGrades: { showsGrades = true },
                        onAttendance: { showsAttendance = true }
                    )
                }
            } else {
                TeacherAssignmentList(
                    institutionName: router.selectedInstitution?.school.name,
                    assignments: assignments,
                    onSelect: viewModel.select
                )
            }
        }
    }

    private func message(_ title: LocalizedStringKey) -> some View {
        VStack(spacing: 12) {
            Text(title)
            Button("Reintentar") {
                guard let context = router.activeContext, context.role == .teacher,
                      let profileID = router.snapshot?.profile.id else { return }
                viewModel.load(profileID: profileID, schoolID: context.schoolID, contextGeneration: router.contextGeneration)
            }
        }
        .padding()
    }
}

private struct TeacherAssignmentList: View {
    let institutionName: String?
    let assignments: [TeacherAssignment]
    let onSelect: (String) -> Void

    var body: some View {
        List {
            if let institutionName {
                Text(institutionName).font(.headline)
            }
            Section("Selecciona una asignación docente") {
                ForEach(assignments) { assignment in
                    Button {
                        onSelect(assignment.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            SubjectVisualBadge(iconKey: assignment.subject.iconKey, colorKey: assignment.subject.colorKey)
                            Text(assignment.subject.name).font(.headline)
                            Text("\(assignment.classroom.name) · \(assignment.academicYear.name)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

#if DEBUG
private let previewTeacherAssignment = TeacherAssignment(
    id: "synthetic-assignment",
    academicYear: .init(id: "synthetic-year", name: "Año sintético"),
    classroom: .init(id: "synthetic-classroom", name: "Curso sintético"),
    subject: .init(id: "synthetic-subject", name: "Matemáticas sintéticas")
)

#Preview("Contexto docente · contenido") {
    NavigationStack {
        TeacherAssignmentList(institutionName: "Institución sintética", assignments: [previewTeacherAssignment], onSelect: { _ in })
            .navigationTitle("Contexto docente")
    }
    .environment(\.locale, Locale(identifier: "es"))
    .preferredColorScheme(.light)
}

#Preview("Teacher context · dark") {
    NavigationStack {
        TeacherAssignmentList(institutionName: "Synthetic institution", assignments: [previewTeacherAssignment], onSelect: { _ in })
            .navigationTitle("Contexto docente")
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}

#Preview("Contexto docente · carga") {
    NavigationStack {
        ProgressView("Cargando información académica")
            .navigationTitle("Contexto docente")
    }
}

#Preview("Contexto docente · vacío") {
    NavigationStack {
        ContentUnavailableView("Sin asignaciones docentes", systemImage: "book.closed")
            .navigationTitle("Contexto docente")
    }
}
#endif
