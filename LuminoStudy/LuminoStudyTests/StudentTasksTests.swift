import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct StudentTasksTests {
    @Test func selectsAuthorizedCurrentYearAndShowsList() async throws {
        let model = StudentTasksViewModel(repository: StudentTasksTestRepository())
        let scope = StudentTasksScope(profileID: "student", schoolID: "school", generation: UUID())
        model.load(scope, online: true)
        for _ in 0..<200 {
            if case .list = model.visibleState(for: scope) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(model.visibleYear(for: scope) == "current")
        #expect(model.visibleState(for: scope) == .list([StudentTaskSummary(id: "task", title: "Example", dueAt: nil, subjectName: "Math", status: "PENDING")]))
        model.select("unauthorized", scope: scope)
        #expect(model.visibleYear(for: scope) == "current")
        model.load(scope, online: false)
        #expect(model.visibleState(for: scope) == .connectionRequired)
        #expect(model.visibleYears(for: scope).isEmpty)
    }

    @Test func lateResponseCannotReplaceNewIdentity() async throws {
        let repository = StudentTasksTestRepository()
        let model = StudentTasksViewModel(repository: repository)
        let old = StudentTasksScope(profileID: "old", schoolID: "old", generation: UUID())
        let current = StudentTasksScope(profileID: "new", schoolID: "new", generation: UUID())
        model.load(old, online: true)
        for _ in 0..<200 {
            if await repository.suspended { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await repository.suspended)
        model.load(current, online: true)
        for _ in 0..<200 {
            if case .list = model.visibleState(for: current) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        await repository.release()
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.visibleState(for: old) == .loading)
        if case .list = model.visibleState(for: current) {} else { Issue.record("Expected current list") }
        model.clear()
        #expect(model.visibleYears(for: current).isEmpty)
    }
}

private actor StudentTasksTestRepository: StudentTasksRepository {
    private var continuation: CheckedContinuation<Void, Never>?
    var suspended: Bool { continuation != nil }
    func release() { continuation?.resume(); continuation = nil }
    func years(schoolID: String) async throws -> [StudentTaskYear] {
        if schoolID == "old" { await withCheckedContinuation { continuation = $0 } }
        return [StudentTaskYear(id: "current", name: "Current", isCurrent: true)]
    }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        [StudentTaskSummary(id: "task", title: "Example", dueAt: nil, subjectName: "Math", status: "PENDING")]
    }
}
