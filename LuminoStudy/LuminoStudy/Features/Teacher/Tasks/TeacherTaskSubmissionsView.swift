import SwiftUI

struct TeacherTaskSubmissionsView: View {
    @ObservedObject var model: TeacherTaskSubmissionsViewModel
    let scope: TeacherTasksScope
    let taskID: String
    var task: TeacherTask? = nil
    var grading: TeacherTaskGradeViewModel? = nil
    @State private var selectedID: String?

    var body: some View {
        Group {
            switch model.visibleState(scope: scope, taskID: taskID) {
            case .loading: ProgressView("Cargando entregas")
            case let .content(rows):
                if rows.isEmpty {
                    ContentUnavailableView("Sin entregas", systemImage: "tray")
                } else {
                    List(rows) { row in
                        Button { selectedID = row.id } label: {
                            VStack(alignment: .leading) {
                                Text(row.studentName).font(.headline)
                                Text(TeacherSubmissionFormatting.status(row.status)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .navigationDestination(item: $selectedID) { id in
                        if let row = rows.first(where: { $0.id == id }) {
                            TeacherTaskSubmissionDetailView(submission: row, task: task, scope: scope, grading: grading,
                                onGraded: { model.load(scope, taskID: taskID); selectedID = nil })
                        }
                    }
                }
            case .connectionRequired:
                message("Se requiere conexión para consultar entregas.")
            case .error:
                message("No se pudieron cargar las entregas.")
            }
        }
        .navigationTitle("Entregas docentes")
        .task(id: scope.generation.uuidString + scope.assignmentID + taskID) { model.load(scope, taskID: taskID) }
        .onDisappear { if selectedID == nil { model.clear() } }
    }

    private func message(_ title: LocalizedStringKey) -> some View {
        VStack {
            Text(title)
            Button("Reintentar") { model.load(scope, taskID: taskID) }
        }.padding()
    }
}

struct TeacherTaskSubmissionDetailView: View {
    let submission: TeacherTaskSubmission
    var task: TeacherTask? = nil
    var scope: TeacherTasksScope? = nil
    var grading: TeacherTaskGradeViewModel? = nil
    var onGraded: () -> Void = {}
    @State private var showsGrade = false
    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section("Estudiante") {
                Text(submission.studentName)
                Text(TeacherSubmissionFormatting.status(submission.status))
                if let date = TeacherTaskFormatting.dueDate(submission.submittedAt, locale: locale) { Text(date) }
            }
            Section("Respuesta entregada") { Text(submission.content ?? "—") }
            if let grade = submission.grade {
                Section("Resultado") {
                    Text("Puntaje: \(grade.score)")
                    if let feedback = grade.feedback { Text(feedback) }
                }
            }
        }
        .navigationTitle("Detalle de entrega")
        .toolbar {
            if let task, !task.academicPeriod.isClosed, task.status == "PUBLISHED", grading != nil {
                Button("Calificar entrega") { showsGrade = true }
            }
        }
        .navigationDestination(isPresented: $showsGrade) {
            if let task, let scope, let grading {
                TeacherTaskGradeView(model: grading, scope: scope, task: task, submission: submission) {
                    showsGrade = false
                    if grading.state == .saved { onGraded() }
                }
            }
        }
    }
}

enum TeacherSubmissionFormatting {
    static func status(_ value: String) -> LocalizedStringKey {
        switch value {
        case "SUBMITTED": return "Entregada"
        case "REVIEWED": return "Revisada"
        case "LATE": return "Tardía"
        default: return "Estado de entrega desconocido"
        }
    }
}

#if DEBUG
nonisolated private let sampleSubmission = TeacherTaskSubmission(id: "sample", enrollmentId: "sample",
    studentName: "Estudiante de ejemplo", content: "Respuesta de ejemplo", submittedAt: "2026-12-16T10:00:00Z",
    status: "SUBMITTED", grade: .init(score: "4", feedback: "Comentario de ejemplo", updatedAt: "2026-12-16T10:00:00Z"))
private struct SubmissionPreviewRepository: TeacherTasksRepository {
    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission] { [sampleSubmission] }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
}
private struct SubmissionPreviewHost: View {
    @StateObject private var model = TeacherTaskSubmissionsViewModel(repository: SubmissionPreviewRepository())
    var body: some View {
        NavigationStack {
            TeacherTaskSubmissionsView(model: model, scope: .init(profileID: "sample", schoolID: "sample",
                assignmentID: "sample", generation: UUID()), taskID: "sample")
        }
    }
}
#Preview("Entregas · ES") {
    SubmissionPreviewHost().environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}
#Preview("Submission · EN") {
    NavigationStack { TeacherTaskSubmissionDetailView(submission: sampleSubmission) }
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
#endif
