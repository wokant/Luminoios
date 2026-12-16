import SwiftUI

struct TeacherTaskGradeView: View {
    @ObservedObject var model: TeacherTaskGradeViewModel
    let scope: TeacherTasksScope
    let task: TeacherTask
    let submission: TeacherTaskSubmission
    let onDone: () -> Void
    @State private var score = ""
    @State private var feedback = ""
    @State private var invalid = false

    var body: some View {
        Group {
            switch model.state {
            case .editing:
                Form {
                    Text(submission.studentName)
                    TextField("Puntaje", text: $score).keyboardType(.decimalPad)
                    TextField("Retroalimentación", text: $feedback, axis: .vertical)
                    if invalid { Text("Revisa los campos y las opciones seleccionadas.").foregroundStyle(.red) }
                    Button("Guardar calificación") {
                        invalid = !model.save(score: score, feedback: feedback)
                    }
                }
            case .saving: ProgressView("Guardando calificación")
            case .saved: Button("Continuar", action: onDone)
            case .conflict:
                VStack {
                    Text("La calificación cambió. Consulta el estado antes de editar.")
                    Button("Consultar estado") { model.reconcile() }
                    if model.latest != nil {
                        Button("Recargar") {
                            if let latest = model.latest {
                                score = latest.grade?.score ?? ""
                                feedback = latest.grade?.feedback ?? ""
                                model.acceptLatestAfterConflict()
                            }
                        }
                    }
                    Button("Cerrar", action: onDone)
                }
            case .uncertain:
                VStack {
                    Text("No se pudo confirmar el resultado. Consulta el estado antes de continuar.")
                    Button("Consultar estado") { model.reconcile() }
                }
            case .unavailable: Text("No se pudieron cargar las entregas.")
            }
        }
        .navigationTitle("Calificar entrega")
        .navigationBarBackButtonHidden(model.state == .uncertain || model.state == .saving)
        .task {
            model.open(scope, task: task, submission: submission)
            score = submission.grade?.score ?? ""
            feedback = submission.grade?.feedback ?? ""
        }
    }
}

#if DEBUG
private struct GradePreviewRepository: TeacherTasksRepository {
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
}
private struct GradePreviewHost: View {
    @StateObject private var model = TeacherTaskGradeViewModel(repository: GradePreviewRepository())
    var body: some View {
        let assignment = TeacherTask.Assignment(id: "assignment", subject: .init(name: "Materia"), classroom: .init(name: "Curso"))
        let task = TeacherTask(id: "task", title: "Tarea de ejemplo", description: nil, dueAt: nil, maxScore: "5",
            status: "PUBLISHED", updatedAt: "2026-12-16T10:00:00Z",
            academicPeriod: .init(id: "period", name: "Periodo", isClosed: false),
            gradingScale: .init(id: "scale", name: "Escala", minimum: "0", maximum: "5"),
            teachingAssignment: assignment, _count: .init(submissions: 1))
        let row = TeacherTaskSubmission(id: "submission", enrollmentId: "enrollment", studentName: "Estudiante de ejemplo",
            content: "Respuesta de ejemplo", submittedAt: "2026-12-16T10:00:00Z", status: "SUBMITTED", grade: nil)
        NavigationStack {
            TeacherTaskGradeView(model: model, scope: .init(profileID: "sample", schoolID: "sample", assignmentID: "assignment", generation: UUID()),
                task: task, submission: row, onDone: {})
        }
    }
}
#Preview("Calificar · ES") { GradePreviewHost().environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light) }
#Preview("Grade · EN") { GradePreviewHost().environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark) }
#endif
