import SwiftUI

struct TeacherGradesView: View {
    @ObservedObject var viewModel: TeacherGradesViewModel
    let scope: TeacherGradesScope

    var body: some View {
        TeacherGradesContent(state: viewModel.visibleState(for: scope), onSave: viewModel.save,
                             onReload: { viewModel.load(scope) })
            .navigationTitle("Calificaciones docentes")
            .task(id: scope) { viewModel.load(scope) }
            .onDisappear { viewModel.clear() }
    }
}

struct TeacherGradesContent: View {
    let state: TeacherGradesState
    let onSave: (String, String, String, String?, String?) -> Void
    let onReload: () -> Void

    var body: some View {
        switch state {
        case .loading: ProgressView("Cargando información académica")
        case .error:
            Text("No se pudo cargar el contexto docente.")
            Button("Reintentar", action: onReload)
        case .uncertain:
            Text("No se pudo confirmar el resultado. Consulta de nuevo antes de registrar otra calificación.")
            Button("Consultar estado", action: onReload)
        case .saving:
            ProgressView("Confirmando calificación")
        case .content(let book):
            if book.assessments.isEmpty || book.students.isEmpty {
                ContentUnavailableView("Sin calificaciones disponibles", systemImage: "list.clipboard")
            } else {
                List {
                    ForEach(book.assessments) { assessment in
                        let closed = book.periods.first { $0.id == assessment.academicPeriodId }?.isClosed ?? true
                        Section(assessment.name) {
                            ForEach(book.students) { student in
                                let grade = student.grades.first { $0.assessmentId == assessment.id }
                                TeacherGradeEditor(
                                    student: student, grade: grade, closed: closed,
                                    onSave: { score, comment, reason in
                                        onSave(assessment.id, student.id, score, comment, reason)
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct TeacherGradeEditor: View {
    let student: TeacherGradebook.Student
    let grade: TeacherGradebook.Student.Grade?
    let closed: Bool
    let onSave: (String, String?, String?) -> Void
    @State private var score: String
    @State private var comment: String
    @State private var reason = ""

    init(student: TeacherGradebook.Student, grade: TeacherGradebook.Student.Grade?, closed: Bool,
         onSave: @escaping (String, String?, String?) -> Void) {
        self.student = student
        self.grade = grade
        self.closed = closed
        self.onSave = onSave
        _score = State(initialValue: grade?.score ?? "")
        _comment = State(initialValue: grade?.comment ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(student.student.firstName) \(student.student.lastName)").font(.headline)
            if let grade { Text(grade.score).foregroundStyle(.secondary) }
            if !closed {
                TextField("Calificación", text: $score).keyboardType(.decimalPad)
                TextField("Comentario", text: $comment)
                if grade != nil { TextField("Motivo de modificación", text: $reason) }
                Button("Guardar") {
                    onSave(score, comment.isEmpty ? nil : comment, reason.isEmpty ? nil : reason)
                }
                .disabled(score.isEmpty || (grade != nil && reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
    }
}

#if DEBUG
private let previewBook = TeacherGradebook(
    assignment: .init(id: "synthetic"), periods: [.init(id: "period", name: "Periodo de ejemplo", isClosed: false)],
    assessments: [.init(id: "assessment", name: "Evaluación de ejemplo", academicPeriodId: "period", maxScore: "5",
                         gradingScale: .init(minimum: "0", maximum: "5"))],
    students: [.init(enrollmentId: "enrollment", student: .init(firstName: "Alex", lastName: "Ejemplo"), grades: [])]
)

#Preview("Calificaciones · ES") {
    NavigationStack { TeacherGradesContent(state: .content(previewBook), onSave: { _, _, _, _, _ in }, onReload: {}) }
        .preferredColorScheme(.light).environment(\.locale, Locale(identifier: "es"))
}
#Preview("Grades · EN dark") {
    NavigationStack { TeacherGradesContent(state: .content(previewBook), onSave: { _, _, _, _, _ in }, onReload: {}) }
        .preferredColorScheme(.dark).environment(\.locale, Locale(identifier: "en"))
}
#Preview("Resultado incierto") {
    TeacherGradesContent(state: .uncertain(nil), onSave: { _, _, _, _, _ in }, onReload: {})
}
#Preview("Carga") {
    TeacherGradesContent(state: .loading, onSave: { _, _, _, _, _ in }, onReload: {})
}
#Preview("Error") {
    TeacherGradesContent(state: .error, onSave: { _, _, _, _, _ in }, onReload: {})
}
#endif
