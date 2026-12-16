import SwiftUI

struct StudentTasksView: View {
    @ObservedObject var viewModel: StudentTasksViewModel
    let scope: StudentTasksScope
    let online: Bool
    @Environment(\.locale) private var locale
    @State private var connectionLost = false
    @State private var selectedTask: String?

    var body: some View {
        Group {
            if !online || connectionLost {
                message("Se requiere conexión para consultar tareas.")
            } else {
                VStack {
                    let years = viewModel.visibleYears(for: scope)
                    if !years.isEmpty {
                        Picker("Año académico", selection: Binding(
                            get: { viewModel.visibleYear(for: scope) ?? "" },
                            set: { viewModel.select($0, scope: scope) }
                        )) {
                            Text("Seleccionar año académico").tag("")
                            ForEach(years) { year in Text(year.name).tag(year.id) }
                        }.padding(.horizontal)
                    }
                    switch viewModel.visibleState(for: scope) {
                    case .loading: ProgressView("Cargando tareas")
                    case .empty: ContentUnavailableView("Sin tareas", systemImage: "checklist")
                    case let .list(tasks):
                        List(tasks) { task in
                            Button { selectedTask = task.id } label: { StudentTaskRow(task: task, locale: locale) }
                                .accessibilityIdentifier("student-task-" + task.id)
                        }
                    case .connectionRequired: message("Se requiere conexión para consultar tareas.")
                    case .error: message("No se pudieron cargar las tareas.")
                    }
                }
            }
        }
        .navigationTitle("Tareas")
        .navigationDestination(item: $selectedTask) { taskID in
            StudentTaskDetailView(model: viewModel, scope: scope, taskID: taskID, online: online && !connectionLost)
        }
        .onChange(of: selectedTask) { _, value in if value == nil { viewModel.clearDetail() } }
        .onChange(of: scope) { _, _ in selectedTask = nil }
        .task(id: scope.generation.uuidString + scope.profileID + scope.schoolID + String(online)) {
            viewModel.load(scope, online: online)
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityLost)) { _ in
            connectionLost = true
            viewModel.clear()
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityRestored)) { _ in
            connectionLost = false
            viewModel.load(scope, online: online)
        }
        .onDisappear { if selectedTask == nil { viewModel.clear() } }
    }

    private func message(_ title: LocalizedStringKey) -> some View {
        VStack {
            Text(title)
            Button("Reintentar") { if !connectionLost { viewModel.load(scope, online: online) } }
        }.padding()
    }
}

struct StudentTaskDetailView: View {
    @ObservedObject var model: StudentTasksViewModel
    let scope: StudentTasksScope
    let taskID: String
    let online: Bool
    @Environment(\.locale) private var locale
    @State private var answer = ""

    var body: some View {
        Group {
            if !online { Text("Se requiere conexión para consultar tareas.") }
            else {
                switch model.visibleDetail(for: scope, taskID: taskID) {
                case .loading: ProgressView("Cargando tareas")
                case let .content(task):
                    List {
                        Section {
                            Text(task.title).font(.headline)
                            Text(task.subjectName)
                            Text(StudentTaskRow.status(task.status))
                        }
                        Section("Fecha de entrega") {
                            if let date = task.dueAt.flatMap({ StudentTaskRow.dueDate($0, locale: locale) }) {
                                Text(date)
                            } else {
                                Text("Sin fecha de entrega")
                            }
                        }
                        Section("Instrucciones") {
                            if let instructions = task.description, !instructions.isEmpty { Text(instructions) }
                            else { Text("Sin instrucciones adicionales") }
                        }
                        if ["SUBMITTED", "GRADED"].contains(task.status) || model.submissionState == .confirmed {
                            StudentTaskResultSection(model: model, scope: scope, taskID: taskID)
                        }
                        if task.periodClosed { Text("Periodo académico cerrado") }
                        if (task.status == "PENDING" && !task.periodClosed) || model.submissionState == .confirmed || model.submissionState == .uncertain || model.submissionState == .checking {
                            Section("Respuesta en texto") {
                                switch model.submissionState {
                                case .editing, .rejected:
                                    if model.submissionState == .rejected { Text("No se pudo guardar la entrega.") }
                                    TextEditor(text: $answer)
                                        .frame(minHeight: 100)
                                        .accessibilityLabel(Text("Respuesta en texto"))
                                        .onChange(of: answer) { _, value in
                                            if value.count > 10000 { answer = String(value.prefix(10000)) }
                                        }
                                    Button("Enviar entrega") {
                                        model.submit(answer, scope: scope, taskID: taskID, online: online)
                                    }.disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                case .sending, .checking: ProgressView("Verificando entrega")
                                case .confirmed: Text("Entrega registrada")
                                case .uncertain:
                                    Text("No se pudo confirmar la entrega. No vuelvas a enviarla.")
                                    Button("Consultar estado de entrega") {
                                        model.reconcile(scope: scope, taskID: taskID, online: online)
                                    }
                                }
                            }
                        }
                    }
                case .connectionRequired: Text("Se requiere conexión para consultar tareas.")
                case .error:
                    VStack {
                        Text("No se pudieron cargar las tareas.")
                        Button("Reintentar") { model.loadDetail(taskID, scope: scope, online: online) }
                    }
                }
            }
        }
        .navigationTitle("Detalle de tarea")
        .task(id: scope.generation.uuidString + taskID + String(online)) {
            model.loadDetail(taskID, scope: scope, online: online)
        }
        .onChange(of: scope) { _, _ in answer = "" }
        .onChange(of: taskID) { _, _ in answer = "" }
        .onDisappear { answer = ""; model.clearDetail() }
    }
}

private struct StudentTaskResultSection: View {
    @ObservedObject var model: StudentTasksViewModel
    let scope: StudentTasksScope
    let taskID: String
    @Environment(\.locale) private var locale

    var body: some View {
        Section("Entrega y resultados") {
            switch model.visibleResult(for: scope, taskID: taskID) {
            case .loading: ProgressView("Cargando resultados")
            case .error:
                Text("No se pudieron cargar los resultados.")
                Button("Reintentar") { model.loadResult(scope: scope, taskID: taskID) }
            case let .content(result):
                if let submission = result.submission {
                    Text("Respuesta enviada").font(.headline)
                    if let content = submission.content, !content.isEmpty { Text(content) }
                    else { Text("Sin respuesta en texto") }
                    if let date = StudentTaskRow.dueDate(submission.submittedAt, locale: locale) { Text(date) }
                    if let grade = submission.grade {
                        Text("Calificación").font(.headline)
                        Text(grade.score)
                        Text("Retroalimentación").font(.headline)
                        if let feedback = grade.feedback { Text(feedback) }
                        else { Text("Sin retroalimentación") }
                    }
                } else { Text("No hay entrega registrada.") }
            }
        }
        .task(id: scope.generation.uuidString + taskID) { model.loadResult(scope: scope, taskID: taskID) }
    }
}

private struct StudentTaskRow: View {
    let task: StudentTaskSummary
    let locale: Locale
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title).font(.headline)
            Text(task.subjectName).font(.subheadline)
            Text(Self.status(task.status)).font(.subheadline)
            if let due = task.dueAt.flatMap({ Self.dueDate($0, locale: locale) }) {
                Text(due).font(.footnote).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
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

    static func status(_ status: String) -> LocalizedStringKey {
        switch status {
        case "PENDING": return "student_tasks_status_pending"
        case "OVERDUE": return "student_tasks_status_overdue"
        case "SUBMITTED": return "student_tasks_status_submitted"
        case "GRADED": return "student_tasks_status_graded"
        default: return "student_tasks_status_unknown"
        }
    }
}

#if DEBUG
private struct StudentTasksPreviewRepository: StudentTasksRepository {
    var language: String = "es"
    func result(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskResult {
        StudentTaskResult(id: taskID, status: "GRADED", submission: .init(
            content: language == "en" ? "Sample answer" : "Respuesta de ejemplo",
            submittedAt: "2026-01-01T12:00:00.000Z",
            grade: .init(score: "4.0", feedback: language == "en" ? "Sample feedback" : "Retroalimentación de ejemplo")))
    }
    func detail(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskDetail {
        StudentTaskDetail(id: taskID, title: language == "en" ? "Sample activity" : "Actividad de ejemplo",
            description: language == "en" ? "Sample instructions" : "Instrucciones de ejemplo",
            dueAt: nil, subjectName: language == "en" ? "Mathematics" : "Matemáticas", status: "GRADED", periodClosed: false)
    }
    func years(schoolID: String) async throws -> [StudentTaskYear] {
        [StudentTaskYear(id: "sample", name: "Año de ejemplo", isCurrent: true)]
    }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        ["PENDING", "OVERDUE", "SUBMITTED", "GRADED"].enumerated().map { index, status in
            StudentTaskSummary(id: String(index), title: "Actividad de ejemplo", dueAt: nil,
                subjectName: "Matemáticas", status: status)
        }
    }
}

private struct StudentTasksPreview: View {
    @StateObject private var model = StudentTasksViewModel(repository: StudentTasksPreviewRepository())
    private let scope = StudentTasksScope(profileID: "sample", schoolID: "sample", generation: UUID())
    var body: some View { StudentTasksView(viewModel: model, scope: scope, online: true) }
}

#Preview("Tareas Student ES") {
    StudentTasksPreview().environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}

#Preview("Student tasks EN dark") {
    StudentTasksPreview().environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
#Preview("Detalle Student ES") {
    StudentTaskDetailPreview(language: "es").environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}
#Preview("Student detail EN dark") {
    StudentTaskDetailPreview(language: "en").environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
private struct StudentTaskDetailPreview: View {
    @StateObject private var model: StudentTasksViewModel
    private let scope = StudentTasksScope(profileID: "sample", schoolID: "sample", generation: UUID())
    init(language: String) {
        _model = StateObject(wrappedValue: StudentTasksViewModel(repository: StudentTasksPreviewRepository(language: language)))
    }
    var body: some View {
        Group {
            if case .list = model.visibleState(for: scope) {
                StudentTaskDetailView(model: model, scope: scope, taskID: "3", online: true)
            } else {
                ProgressView()
            }
        }.task { model.load(scope, online: true) }
    }
}
#endif
