import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct StudentTasksResultsTests {
    @Test func historicalSubmissionWithoutTextDecodes() throws {
        let json = #"{"id":"task","status":"GRADED","submission":{"content":null,"submittedAt":"2026-01-01T12:00:00Z","grade":{"score":"4","feedback":null}}}"#
        let result = try JSONDecoder().decode(StudentTaskResult.self, from: Data(json.utf8))
        #expect(result.submission?.content == nil)
        #expect(result.submission?.grade?.score == "4")
    }

    @Test func resultsAreClearedWhenIdentityChanges() async throws {
        let repository = ResultsRepository()
        let model = StudentTasksViewModel(repository: repository)
        let scope = StudentTasksScope(profileID: "student", schoolID: "school", generation: UUID())
        model.load(scope, online: true)
        for _ in 0..<200 {
            if case .list = model.state { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        model.loadDetail("task", scope: scope, online: true)
        for _ in 0..<200 {
            if case .content = model.detailState { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        model.loadResult(scope: scope, taskID: "task")
        for _ in 0..<200 {
            if case .content = model.visibleResult(for: scope, taskID: "task") { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        if case let .content(result) = model.visibleResult(for: scope, taskID: "task") {
            #expect(result.submission?.grade?.score == "4")
        } else { Issue.record("Expected authorized result") }
        let other = StudentTasksScope(profileID: "other", schoolID: "school", generation: UUID())
        model.load(other, online: false)
        #expect(model.visibleResult(for: scope, taskID: "task") == .loading)
        #expect(model.visibleResult(for: other, taskID: "task") == .loading)
    }
}

private struct ResultsRepository: StudentTasksRepository {
    func years(schoolID: String) async throws -> [StudentTaskYear] { [StudentTaskYear(id: "year", name: "Year", isCurrent: true)] }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        [StudentTaskSummary(id: "task", title: "Example", dueAt: nil, subjectName: "Math", status: "GRADED")]
    }
    func detail(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskDetail {
        StudentTaskDetail(id: taskID, title: "Example", description: nil, dueAt: nil, subjectName: "Math", status: "GRADED", periodClosed: false)
    }
    func result(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskResult {
        StudentTaskResult(id: taskID, status: "GRADED", submission: .init(content: "Synthetic answer",
            submittedAt: "2026-01-01T12:00:00Z", grade: .init(score: "4", feedback: "Synthetic feedback")))
    }
}
