import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherTaskSubmissionsTests {
    @Test func lateResponseCannotExposePreviousContext() async throws {
        let repository = SuspendedSubmissionRepository()
        let model = TeacherTaskSubmissionsViewModel(repository: repository)
        let old = TeacherTasksScope(profileID: "old", schoolID: "school", assignmentID: "old", generation: UUID())
        let current = TeacherTasksScope(profileID: "new", schoolID: "school", assignmentID: "new", generation: UUID())
        model.load(old, taskID: "task")
        for _ in 0..<200 {
            if await repository.suspended { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await repository.suspended)
        model.load(current, taskID: "task")
        for _ in 0..<200 {
            if case .content = model.visibleState(scope: current, taskID: "task") { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        await repository.release()
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.visibleState(scope: old, taskID: "task") == .loading)
        #expect(model.visibleState(scope: current, taskID: "task") == .content([]))
        model.clear()
        #expect(model.visibleState(scope: current, taskID: "task") == .loading)
    }
}

private actor SuspendedSubmissionRepository: TeacherTasksRepository {
    private var continuation: CheckedContinuation<Void, Never>?
    var suspended: Bool { continuation != nil }
    func release() { continuation?.resume(); continuation = nil }
    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission] {
        if assignmentID == "old" {
            await withCheckedContinuation { continuation = $0 }
            throw HTTPClientError.timedOut
        }
        return []
    }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
}
