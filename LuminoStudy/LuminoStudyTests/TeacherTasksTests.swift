import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherTasksTests {
    @Test func formatsTaskDueDateInSelectedLocale() throws {
        let timestamp = "2026-12-20T15:30:00.000Z"
        let spanish = try #require(TeacherTaskFormatting.dueDate(timestamp, locale: Locale(identifier: "es_CO")))
        let english = try #require(TeacherTaskFormatting.dueDate(timestamp, locale: Locale(identifier: "en_US")))
        #expect(spanish != english)
        #expect(!spanish.contains("T15:30"))
        #expect(TeacherTaskFormatting.dueDate("invalid", locale: .current) == nil)
        #expect(TeacherTaskFormatting.dueDate("2026-12-20T15:30:00Z", locale: .current) != nil)
    }

    @Test func lateListCannotReplaceNewContext() async throws {
        let repository = SuspendedTeacherTasksRepository()
        let model = TeacherTasksViewModel(repository: repository)
        let old = TeacherTasksScope(profileID: "old", schoolID: "school", assignmentID: "a", generation: UUID())
        let current = TeacherTasksScope(profileID: "new", schoolID: "school", assignmentID: "b", generation: UUID())
        model.load(old)
        for _ in 0..<200 {
            if await repository.isSuspended { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await repository.isSuspended)
        model.load(current)
        for _ in 0..<200 {
            if case .list = model.visibleState(for: current) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        await repository.release()
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.visibleState(for: old) == .loading)
        if case let .list(tasks) = model.visibleState(for: current) {
            #expect(tasks.isEmpty)
        } else { Issue.record("Expected current context list") }
        model.clear()
        #expect(model.visibleState(for: current) == .loading)
    }
}

private actor SuspendedTeacherTasksRepository: TeacherTasksRepository {
    private var continuation: CheckedContinuation<Void, Never>?
    var isSuspended: Bool { continuation != nil }
    func release() { continuation?.resume(); continuation = nil }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] {
        if assignmentID == "a" {
            await withCheckedContinuation { continuation = $0 }
            throw HTTPClientError.timedOut
        }
        return []
    }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask {
        throw HTTPClientError.invalidResponse
    }
}
