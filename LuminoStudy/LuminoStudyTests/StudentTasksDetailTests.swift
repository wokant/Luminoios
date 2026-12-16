import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct StudentTasksDetailTests {
    @Test func detailRequiresAuthorizedSelectionAndClearsOnContextChange() async throws {
        let model = StudentTasksViewModel(repository: DetailTestRepository())
        let scope = StudentTasksScope(profileID: "student", schoolID: "school", generation: UUID())
        model.load(scope, online: true)
        for _ in 0..<200 {
            if case .list = model.visibleState(for: scope) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        model.loadDetail("task", scope: scope, online: true)
        for _ in 0..<200 {
            if case .content = model.visibleDetail(for: scope, taskID: "task") { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        if case let .content(detail) = model.visibleDetail(for: scope, taskID: "task") {
            #expect(detail.description == "Synthetic instructions")
        } else { Issue.record("Expected authorized detail") }
        let next = StudentTasksScope(profileID: "other", schoolID: "school", generation: UUID())
        model.load(next, online: false)
        #expect(model.visibleDetail(for: scope, taskID: "task") == .loading)
        model.loadDetail("task", scope: next, online: true)
        #expect(model.visibleDetail(for: next, taskID: "task") == .loading)
    }
}
private struct DetailTestRepository: StudentTasksRepository {
    func years(schoolID: String) async throws -> [StudentTaskYear] { [StudentTaskYear(id: "year", name: "Year", isCurrent: true)] }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        [StudentTaskSummary(id: "task", title: "Example", dueAt: nil, subjectName: "Math", status: "PENDING")]
    }
    func detail(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskDetail {
        StudentTaskDetail(id: taskID, title: "Example", description: "Synthetic instructions", dueAt: nil,
            subjectName: "Math", status: "PENDING", periodClosed: false)
    }
}
