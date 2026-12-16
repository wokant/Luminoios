import SwiftUI

struct TeacherTaskAuthoringView: View {
    @ObservedObject var model: TeacherTaskAuthoringViewModel
    let scope: TeacherTasksScope
    let task: TeacherTask?
    let onDone: () -> Void
    @State private var title = ""
    @State private var description = ""
    @State private var score = ""
    @State private var period = ""
    @State private var scale = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date()
    @State private var publish = false
    @State private var attempted = false

    var body: some View {
        Group {
            switch model.state {
            case .loading, .saving: ProgressView("Guardando o cargando tarea")
            case .editing:
                if let options = model.options {
                    Form {
                        TextField("Título", text: $title)
                        TextField("Instrucciones", text: $description, axis: .vertical)
                        TextField("Puntaje máximo", text: $score).keyboardType(.decimalPad)
                        if task == nil {
                            Picker("Periodo académico", selection: $period) {
                                ForEach(options.periods.filter { !$0.isClosed }) { Text($0.name).tag($0.id) }
                            }
                            Picker("Escala", selection: $scale) {
                                ForEach(options.scales) { Text($0.name).tag($0.id) }
                            }
                        }
                        if task?.dueAt == nil {
                            Toggle("Fecha de entrega", isOn: $hasDueDate)
                        }
                        if hasDueDate { DatePicker("Fecha de entrega", selection: $dueDate) }
                        if task?.status == "DRAFT" { Toggle("Publicar tarea", isOn: $publish) }
                        if attempted {
                            Text("Revisa los campos y las opciones seleccionadas.")
                                .foregroundStyle(.red)
                                .accessibilityAddTraits(.updatesFrequently)
                        }
                        Button("Guardar") {
                            let formatter = ISO8601DateFormatter()
                            let due = hasDueDate ? formatter.string(from: dueDate) : nil
                            attempted = !TeacherTaskAuthoringValidation.isValid(title: title, description: description,
                                dueAt: due, maxScore: score, periodID: period, scaleID: scale, options: options)
                            guard !attempted else { return }
                            model.save(title: title, description: description, dueAt: due, maxScore: score,
                                periodID: period, scaleID: scale, publish: publish)
                        }
                    }
                }
            case .saved: Button("Continuar", action: onDone)
            case .conflict:
                VStack {
                    Text("La tarea cambió. Recarga antes de editar.")
                    Button("Recargar") { model.reconcile() }
                    Button("Cerrar", action: onDone)
                }
            case .uncertain:
                VStack {
                    Text("No se pudo confirmar el resultado. Consulta el estado antes de continuar.")
                    Button("Consultar estado") { model.reconcile() }
                }
            case .unavailable:
                VStack {
                    Text("No se pudo cargar la configuración de tareas.")
                    Button("Reintentar") { model.open(scope, task: task) }
                }
            }
        }
        .navigationBarBackButtonHidden(model.state == .uncertain || model.state == .saving)
        .interactiveDismissDisabled(model.state == .uncertain || model.state == .saving)
        .navigationTitle(task == nil ? Text("Crear tarea") : Text("Editar tarea"))
        .onReceive(model.$options) { options in
            guard let options else { return }
            let selection = TeacherTaskAuthoringValidation.selection(periodID: period, scaleID: scale, options: options)
            period = selection.period
            scale = selection.scale
        }
        .onChange(of: model.reloaded?.updatedAt) { _, _ in
            guard let refreshed = model.reloaded else { return }
            title = refreshed.title
            description = refreshed.description ?? ""
            score = refreshed.maxScore
            publish = refreshed.status == "PUBLISHED"
            hasDueDate = false
            if let due = refreshed.dueAt {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: due) ?? ISO8601DateFormatter().date(from: due) { dueDate = date; hasDueDate = true }
            }
        }
        .task {
            title = task?.title ?? ""
            description = task?.description ?? ""
            score = task?.maxScore ?? ""
            period = task?.academicPeriod.id ?? ""
            scale = task?.gradingScale.id ?? ""
            publish = task?.status == "PUBLISHED"
            if let due = task?.dueAt {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = formatter.date(from: due) ?? ISO8601DateFormatter().date(from: due) {
                    dueDate = date; hasDueDate = true
                }
            }
            model.open(scope, task: task)
        }
    }
}

#if DEBUG
private struct AuthoringPreviewRepository: TeacherTasksRepository {
    func options(schoolID: String, assignmentID: String) async throws -> TeacherTaskOptions {
        .init(periods: [.init(id: "period", name: "Periodo de ejemplo", isClosed: false)],
              scales: [.init(id: "scale", name: "Escala de ejemplo", minimum: "0", maximum: "5")])
    }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
    func create(schoolID: String, input: TeacherTaskCreate) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
    func update(schoolID: String, taskID: String, input: TeacherTaskUpdate) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
}
#Preview("Crear tarea · ES") {
    NavigationStack {
        TeacherTaskAuthoringView(model: TeacherTaskAuthoringViewModel(repository: AuthoringPreviewRepository()),
            scope: .init(profileID: "sample", schoolID: "sample", assignmentID: "sample", generation: UUID()), task: nil, onDone: {})
    }.environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}
#Preview("Create task · EN") {
    NavigationStack {
        TeacherTaskAuthoringView(model: TeacherTaskAuthoringViewModel(repository: AuthoringPreviewRepository()),
            scope: .init(profileID: "sample", schoolID: "sample", assignmentID: "sample", generation: UUID()), task: nil, onDone: {})
    }.environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
#endif
