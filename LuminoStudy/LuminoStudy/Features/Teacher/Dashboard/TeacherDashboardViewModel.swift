import Combine
import Foundation

struct TeacherDashboardContent: Equatable {
    let selected: TeacherAssignment
    let assignments: [TeacherAssignment]
}

@MainActor
final class TeacherDashboardViewModel: ObservableObject {
    func content(selectedID: String, assignments: [TeacherAssignment]) -> TeacherDashboardContent? {
        guard let selected = assignments.first(where: { $0.id == selectedID }) else { return nil }
        return .init(selected: selected, assignments: assignments)
    }

    func authorizedSelection(_ id: String, in content: TeacherDashboardContent) -> String? {
        content.assignments.first(where: { $0.id == id })?.id
    }
}
