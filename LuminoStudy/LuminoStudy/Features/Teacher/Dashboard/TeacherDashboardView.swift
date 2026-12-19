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
                Text("\(content.selected.classroom.name) · \(content.selected.academicYear.name)")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Cambiar asignación", action: onChangeAssignment)
            }
            Section("Consulta académica") {
                Button("Horario de clases") { onOpen(.schedule) }
                Button("Estudiantes autorizados") { onOpen(.students) }
                Button("Tareas docentes", action: onTasks)
                Button("Calificaciones docentes", action: onGrades)
                Button("Asistencia docente", action: onAttendance)
            }
            Section("Asignaturas y grupos") {
                ForEach(subjectGroups, id: \.id) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.name).font(.headline)
                        ForEach(group.assignments) { assignment in
                            Button {
                                onSelect(assignment.id)
                            } label: {
                                HStack {
                                    Text("\(assignment.classroom.name) · \(assignment.academicYear.name)")
                                    Spacer()
                                    if assignment.id == content.selected.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            .accessibilityAddTraits(assignment.id == content.selected.id ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .navigationTitle("Inicio docente")
    }
    private struct SubjectGroup {
        let id: String
        let name: String
        var assignments: [TeacherAssignment]
    }

    private var subjectGroups: [SubjectGroup] {
        var groups: [SubjectGroup] = []
        for assignment in content.assignments {
            if let index = groups.firstIndex(where: { $0.id == assignment.subject.id }) {
                groups[index].assignments.append(assignment)
            } else {
                groups.append(SubjectGroup(id: assignment.subject.id, name: assignment.subject.name, assignments: [assignment]))
            }
        }
        return groups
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
