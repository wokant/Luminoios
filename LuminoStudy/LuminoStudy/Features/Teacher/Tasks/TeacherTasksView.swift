import SwiftUI

struct TeacherTasksView: View {
    @ObservedObject var viewModel: TeacherTasksViewModel
    let scope: TeacherTasksScope
    @State private var selectedID: String?
    @State private var authoring = false

    var body: some View {
        content
            .navigationTitle("Tareas docentes")
            .toolbar { Button("Crear tarea") { authoring = true } }
            .navigationDestination(isPresented: $authoring) {
                TeacherTaskAuthoringView(model: viewModel.authoring, scope: scope, task: nil) {
                    authoring = false; viewModel.load(scope)
                }
            }
            .onChange(of: authoring) { _, active in if !active { viewModel.load(scope) } }
            .task(id: scope.generation.uuidString + scope.assignmentID) { selectedID = nil; viewModel.load(scope) }
            .navigationDestination(item: $selectedID) { id in
                TeacherTaskDetailView(viewModel: viewModel, scope: scope, taskID: id)
            }
            .onChange(of: selectedID) { _, id in
                if id == nil { viewModel.load(scope) }
            }
    }

    @ViewBuilder private var content: some View {
        switch viewModel.visibleState(for: scope) {
        case .loading: ProgressView("Cargando tareas")
        case let .list(tasks):
            if tasks.isEmpty {
                ContentUnavailableView("Sin tareas", systemImage: "checklist")
            } else {
                List(tasks) { task in
                    Button { selectedID = task.id } label: { TeacherTaskRow(task: task) }
                        .accessibilityIdentifier("teacher-task-\(task.id)")
                }
            }
        case .connectionRequired: message("Se requiere conexión para consultar tareas.")
        case .error: message("No se pudieron cargar las tareas.")
        case .detail: ProgressView()
        }
    }

    private func message(_ title: LocalizedStringKey) -> some View {
        VStack {
            Text(title)
            Button("Reintentar") { viewModel.load(scope) }
        }.padding()
    }
}

private struct TeacherTaskRow: View {
    let task: TeacherTask
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title).font(.headline)
            Text(TeacherTaskFormatting.statusLabel(task.status))
            if let due = task.dueAt.flatMap({ TeacherTaskFormatting.dueDate($0, locale: locale) }) {
                Text(due).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

enum TeacherTaskFormatting {
    static func statusLabel(_ status: String) -> LocalizedStringKey {
        switch status {
        case "DRAFT": return "Borrador"
        case "PUBLISHED": return "Publicada"
        case "ARCHIVED": return "Archivada"
        default: return "Estado de tarea desconocido"
        }
    }

    static func dueDate(_ value: String, locale: Locale) -> String? {
        let parser = ISO8601DateFormatter()
        let date = parser.date(from: value) ?? {
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return parser.date(from: value)
        }()
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

struct TeacherTaskDetailView: View {
    @ObservedObject var viewModel: TeacherTasksViewModel
    let scope: TeacherTasksScope
    let taskID: String
    @State private var editing = false
    @State private var showsSubmissions = false

    var body: some View {
        Group {
            switch viewModel.visibleState(for: scope) {
            case let .detail(task):
                if task.id == taskID {
                    List {
                        if !task.academicPeriod.isClosed {
                            Button("Editar tarea") { editing = true }
                        }
                        Button("Consultar entregas") { showsSubmissions = true }
                        TeacherTaskRow(task: task)
                        if let description = task.description { Text(description) }
                        Text(task.teachingAssignment.subject.name)
                        Text(task.teachingAssignment.classroom.name)
                        Text(task.academicPeriod.name)
                        Text("Puntaje máximo: \(task.maxScore)")
                        Text("Entregas: \(task._count.submissions)")
                    }
                } else { ProgressView() }
            case .connectionRequired:
                VStack { Text("Se requiere conexión para consultar tareas."); Button("Reintentar") { viewModel.load(scope, taskID: taskID) } }
            case .error:
                VStack { Text("No se pudieron cargar las tareas."); Button("Reintentar") { viewModel.load(scope, taskID: taskID) } }
            default: ProgressView("Cargando tareas")
            }
        }
        .navigationDestination(isPresented: $showsSubmissions) {
            if case let .detail(task) = viewModel.visibleState(for: scope), task.id == taskID {
                TeacherTaskSubmissionsView(model: viewModel.submissions, scope: scope, taskID: taskID, task: task, grading: viewModel.grading)
            }
        }
        .navigationDestination(isPresented: $editing) {
            if case let .detail(task) = viewModel.visibleState(for: scope) {
                TeacherTaskAuthoringView(model: viewModel.authoring, scope: scope, task: task) {
                    editing = false; viewModel.load(scope, taskID: taskID)
                }
            }
        }
        .onChange(of: editing) { _, active in if !active { viewModel.load(scope, taskID: taskID) } }
        .navigationTitle("Detalle de tarea")
        .task(id: taskID) { viewModel.load(scope, taskID: taskID) }
    }
}

#if DEBUG
private nonisolated func sampleTeacherTask() -> TeacherTask {
    TeacherTask(id: "synthetic", title: "Tarea de ejemplo", description: "Instrucciones de ejemplo",
        dueAt: "2026-12-20T15:30:00.000Z", maxScore: "5", status: "PUBLISHED", updatedAt: "2026-01-01",
        academicPeriod: .init(id: "period", name: "Periodo de ejemplo", isClosed: false),
        gradingScale: .init(id: "scale", name: "Escala", minimum: "0", maximum: "5"),
        teachingAssignment: .init(id: "assignment", subject: .init(name: "Matemáticas"), classroom: .init(name: "Curso de ejemplo")),
        _count: .init(submissions: 2))
}

private struct TeacherTasksPreviewRepository: TeacherTasksRepository {
    var empty = false
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { empty ? [] : [sampleTeacherTask()] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { sampleTeacherTask() }
}

private struct TeacherTasksPreviewHost: View {
    @StateObject private var model: TeacherTasksViewModel
    private let scope = TeacherTasksScope(profileID: "sample", schoolID: "sample", assignmentID: "assignment", generation: UUID())
    let detail: Bool
    init(empty: Bool = false, detail: Bool = false) {
        _model = StateObject(wrappedValue: TeacherTasksViewModel(repository: TeacherTasksPreviewRepository(empty: empty)))
        self.detail = detail
    }
    var body: some View {
        NavigationStack {
            if detail { TeacherTaskDetailView(viewModel: model, scope: scope, taskID: sampleTeacherTask().id) }
            else { TeacherTasksView(viewModel: model, scope: scope) }
        }
    }
}

#Preview("Tareas · lista · ES") {
    TeacherTasksPreviewHost().environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}
#Preview("Task · detail · EN") {
    TeacherTasksPreviewHost(detail: true).environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
#Preview("Tareas · vacío") {
    TeacherTasksPreviewHost(empty: true).environment(\.locale, Locale(identifier: "es"))
}
#endif
