import SwiftUI

struct TeacherAttendanceView: View {
    @ObservedObject var viewModel: TeacherAttendanceViewModel
    let scope: TeacherAttendanceScope
    @State private var date: Date

    init(viewModel: TeacherAttendanceViewModel, scope: TeacherAttendanceScope) {
        self.viewModel = viewModel
        self.scope = scope
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        _date = State(initialValue: viewModel.pendingDate(for: scope).flatMap(formatter.date(from:)) ?? Date())
    }

    private var dateString: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    var body: some View {
        VStack {
            DatePicker("Fecha", selection: $date, displayedComponents: .date)
                .padding(.horizontal)
                .disabled(viewModel.state == .uncertain || viewModel.state == .saving)
            TeacherAttendanceContent(state: viewModel.visibleState(for: scope, date: dateString),
                                     onSave: viewModel.save, onReload: {
                                         if viewModel.state == .uncertain { viewModel.reconcile() }
                                         else { viewModel.load(scope, date: dateString) }
                                     })
            if viewModel.visibleState(for: scope, date: dateString) == .uncertain && viewModel.reviewedBook != nil {
                if let value = viewModel.reviewedValue { Text(value) }
                Button("Aceptar estado consultado y descartar intento", action: viewModel.discardPendingAfterReview)
            }
        }
        .navigationTitle("Asistencia docente")
        .task(id: dateString) { viewModel.load(scope, date: dateString) }
    }
}

struct TeacherAttendanceContent: View {
    let state: TeacherAttendanceState
    let onSave: (String, TeacherAttendanceStatus, String?) -> Void
    let onReload: () -> Void

    var body: some View {
        switch state {
        case .loading, .saving: ProgressView("Cargando información académica")
        case .connectionRequired:
            Text("Se requiere conexión para acceder al portal docente.")
            Button("Reintentar", action: onReload)
        case .error:
            Text("No se pudo cargar el contexto docente.")
            Button("Reintentar", action: onReload)
        case .uncertain:
            Text("No se pudo confirmar la asistencia. Consulta el estado antes de volver a registrar.")
            Button("Consultar estado", action: onReload)
        case .content(let book):
            if book.students.isEmpty {
                ContentUnavailableView("Sin estudiantes autorizados", systemImage: "person.2")
            } else {
                List(book.students) { student in
                    TeacherAttendanceEditor(student: student, writable: book.writable) { status, note in
                        onSave(student.id, status, note)
                    }
                }
            }
        }
    }
}

private struct TeacherAttendanceEditor: View {
    let student: TeacherAttendanceBook.Student
    let writable: Bool
    let onSave: (TeacherAttendanceStatus, String?) -> Void
    @State private var status: TeacherAttendanceStatus?
    @State private var note: String

    init(student: TeacherAttendanceBook.Student, writable: Bool, onSave: @escaping (TeacherAttendanceStatus, String?) -> Void) {
        self.student = student
        self.writable = writable
        self.onSave = onSave
        _status = State(initialValue: student.record?.status)
        _note = State(initialValue: student.record?.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text("\(student.student.firstName) \(student.student.lastName)").font(.headline)
            if let record = student.record { Text(record.status.label).foregroundStyle(.secondary) }
            if writable {
                Picker("Estado de asistencia", selection: $status) {
                    Text("Seleccionar estado").tag(nil as TeacherAttendanceStatus?)
                    ForEach(TeacherAttendanceStatus.allCases, id: \.self) { option in
                        Text(option.label).tag(Optional(option))
                    }
                }
                TextField("Comentario", text: $note)
                Button("Guardar") {
                    if let status { onSave(status, note.isEmpty ? nil : note) }
                }
                .buttonStyle(.borderless)
                .disabled(status == nil || note.count > 500)
            }
        }
    }
}

private extension TeacherAttendanceStatus {
    var label: LocalizedStringKey {
        switch self {
        case .present: "Presente"
        case .absent: "Ausente"
        case .late: "Tarde"
        case .justified: "Justificado"
        }
    }
}

#if DEBUG
private let sampleAttendance = TeacherAttendanceBook(assignment: .init(id: "synthetic"), date: "2026-01-01", writable: true, students: [
    .init(enrollmentId: "synthetic", student: .init(firstName: "Alex", lastName: "Ejemplo"), record: nil)
])
#Preview("Asistencia · ES") {
    TeacherAttendanceContent(state: .content(sampleAttendance), onSave: { _, _, _ in }, onReload: {})
        .environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}
#Preview("Attendance · EN dark") {
    TeacherAttendanceContent(state: .content(sampleAttendance), onSave: { _, _, _ in }, onReload: {})
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
#Preview("Carga") { TeacherAttendanceContent(state: .loading, onSave: { _, _, _ in }, onReload: {}) }
#Preview("Resultado incierto") { TeacherAttendanceContent(state: .uncertain, onSave: { _, _, _ in }, onReload: {}) }
#endif
