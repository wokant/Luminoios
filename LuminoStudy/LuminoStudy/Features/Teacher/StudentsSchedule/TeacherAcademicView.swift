import SwiftUI

struct TeacherAcademicView: View {
    @ObservedObject var viewModel: TeacherStudentsScheduleViewModel
    let assignment: TeacherAssignment
    let scope: TeacherAcademicScope

    var body: some View {
        TeacherAcademicContent(state: viewModel.visibleState(for: scope), onRetry: {
            viewModel.load(scope: scope, assignment: assignment)
        })
        .navigationTitle(Text(scope.page == .students ? LocalizedStringKey("Estudiantes autorizados") : LocalizedStringKey("Horario de clases")))
        .task(id: scope) { viewModel.load(scope: scope, assignment: assignment) }
        .onDisappear { viewModel.clear() }
    }
}

struct TeacherAcademicContent: View {
    @Environment(\.locale) private var locale
    let state: TeacherAcademicState
    let onRetry: () -> Void

    var body: some View {
        switch state {
        case .loading: ProgressView("Cargando información académica")
        case .students(let students):
            if students.isEmpty {
                ContentUnavailableView("Sin estudiantes autorizados", systemImage: "person.2")
            } else {
                List(students) { student in
                    Text("\(student.student.firstName) \(student.student.lastName)")
                }
            }
        case .schedule(let entries):
            if entries.isEmpty {
                ContentUnavailableView("Sin clases programadas", systemImage: "calendar")
            } else {
                List(entries) { entry in
                    VStack(alignment: .leading) {
                        Text(dayName(entry.dayOfWeek)).font(.headline)
                        Text(time(entry.startsAt) + " – " + time(entry.endsAt))
                        if let room = entry.room, !room.isEmpty { Text(room).foregroundStyle(.secondary) }
                    }
                }
            }
        case .connectionRequired:
            Text("Se requiere conexión para acceder al portal docente.")
            Button("Reintentar", action: onRetry)
        case .error:
            Text("No se pudo cargar el contexto docente.")
            Button("Reintentar", action: onRetry)
        }
    }
    private func dayName(_ day: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        let symbols = formatter.weekdaySymbols ?? []
        guard (1...7).contains(day), symbols.count == 7 else { return "" }
        return symbols[day % 7]
    }

    private func time(_ value: String) -> String {
        let parser = ISO8601DateFormatter()
        guard let date = parser.date(from: value) ?? {
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return parser.date(from: value)
        }() else { return value }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

}

#if DEBUG
private let syntheticStudent = TeacherStudent(id: "synthetic-enrollment", student: .init(firstName: "Alex", lastName: "Ejemplo"))

#Preview("Estudiantes · ES") {
    NavigationStack { TeacherAcademicContent(state: .students([syntheticStudent]), onRetry: {}) }
        .environment(\.locale, Locale(identifier: "es")).preferredColorScheme(.light)
}

#Preview("Students · EN dark") {
    NavigationStack { TeacherAcademicContent(state: .students([syntheticStudent]), onRetry: {}) }
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}

#Preview("Horario · vacío") {
    NavigationStack { TeacherAcademicContent(state: .schedule([]), onRetry: {}) }
}

#Preview("Horario · contenido") {
    NavigationStack {
        TeacherAcademicContent(state: .schedule([.init(id: "synthetic", dayOfWeek: 1, startsAt: "08:00", endsAt: "09:00",
                                                         room: "Aula de ejemplo", teachingAssignment: .init(id: "assignment"))]), onRetry: {})
    }
}

#Preview("Docente · conexión") { TeacherAcademicContent(state: .connectionRequired, onRetry: {}) }
#Preview("Docente · carga") { TeacherAcademicContent(state: .loading, onRetry: {}) }
#Preview("Docente · error") { TeacherAcademicContent(state: .error, onRetry: {}) }
#endif
