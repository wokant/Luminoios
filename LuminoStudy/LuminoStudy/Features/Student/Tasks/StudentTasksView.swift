import SwiftUI

struct StudentTasksView: View {
    @ObservedObject var viewModel: StudentTasksViewModel
    let scope: StudentTasksScope
    let online: Bool
    @Environment(\.locale) private var locale
    @State private var connectionLost = false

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
                        List(tasks) { task in StudentTaskRow(task: task, locale: locale) }
                    case .connectionRequired: message("Se requiere conexión para consultar tareas.")
                    case .error: message("No se pudieron cargar las tareas.")
                    }
                }
            }
        }
        .navigationTitle("Tareas")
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
        .onDisappear { viewModel.clear() }
    }

    private func message(_ title: LocalizedStringKey) -> some View {
        VStack {
            Text(title)
            Button("Reintentar") { if !connectionLost { viewModel.load(scope, online: online) } }
        }.padding()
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

    private static func dueDate(_ value: String, locale: Locale) -> String? {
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
#endif
