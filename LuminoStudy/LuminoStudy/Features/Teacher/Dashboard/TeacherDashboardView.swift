import SwiftUI

struct TeacherDashboardView: View {
    let content: TeacherDashboardContent
    let onSelect: (String) -> Void
    let onChangeAssignment: () -> Void
    var onOpen: (TeacherAcademicPage) -> Void = { _ in }
    var onTasks: () -> Void = {}
    var onGrades: () -> Void = {}
    var onAttendance: () -> Void = {}

    var body: some View {
        List {
            Section("Asignación activa") {
                Text(content.selected.subject.name).font(.headline)
                Text(content.selected.classroom.name)
                Text(content.selected.academicYear.name).foregroundStyle(.secondary)
                Button("Cambiar asignación", action: onChangeAssignment)
            }
            Section("Consulta académica") {
                Button("Estudiantes autorizados") { onOpen(.students) }
                Button("Horario de clases") { onOpen(.schedule) }
                Button("Tareas docentes", action: onTasks)
                Button("Calificaciones docentes", action: onGrades)
                Button("Asistencia docente", action: onAttendance)
            }
            Section("Cursos y asignaturas") {
                ForEach(content.assignments) { assignment in
                    Button {
                        onSelect(assignment.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(assignment.subject.name)
                            Text(assignment.classroom.name).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityAddTraits(assignment.id == content.selected.id ? .isSelected : [])
                }
            }
        }
        .navigationTitle("Inicio docente")
    }
}

#if DEBUG
private let sampleTeacherDashboardAssignment = TeacherAssignment(
    id: "synthetic-assignment",
    academicYear: .init(id: "year", name: "Año de ejemplo"),
    classroom: .init(id: "class", name: "Curso de ejemplo"),
    subject: .init(id: "subject", name: "Matemáticas de ejemplo")
)

#Preview("Docente · inicio · ES") {
    NavigationStack {
        TeacherDashboardView(content: .init(selected: sampleTeacherDashboardAssignment, assignments: [sampleTeacherDashboardAssignment]),
                             onSelect: { _ in }, onChangeAssignment: {})
    }
    .environment(\.locale, Locale(identifier: "es"))
    .preferredColorScheme(.light)
}

#Preview("Teacher · dashboard · EN") {
    NavigationStack {
        TeacherDashboardView(content: .init(selected: sampleTeacherDashboardAssignment, assignments: [sampleTeacherDashboardAssignment]),
                             onSelect: { _ in }, onChangeAssignment: {})
    }
    .environment(\.locale, Locale(identifier: "en"))
    .preferredColorScheme(.dark)
}
#endif
