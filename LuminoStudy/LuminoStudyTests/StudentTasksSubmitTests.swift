import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct StudentTasksSubmitTests {
    @Test func uncertainWriteIsReadOnlyAndCannotBeResent() async throws {
        let repository = SubmissionTestRepository()
        let store = MemoryStudentTaskWriteStore()
        let model = StudentTasksViewModel(repository: repository, writeStore: store)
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
        model.submit("Synthetic answer", scope: scope, taskID: "task", online: true)
        for _ in 0..<200 {
            if model.submissionState == .uncertain { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        model.submit("Synthetic answer", scope: scope, taskID: "task", online: true)
        #expect(await repository.writes == 1)
        #expect(model.submissionState == .uncertain)
        model.clear()
        let recreated = StudentTasksViewModel(repository: repository, writeStore: store)
        recreated.load(scope, online: true)
        for _ in 0..<200 {
            if case .list = recreated.state { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        recreated.loadDetail("task", scope: scope, online: true)
        for _ in 0..<200 {
            if recreated.submissionState == .uncertain { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(recreated.submissionState == .uncertain)
        recreated.submit("Synthetic answer", scope: scope, taskID: "task", online: true)
        await repository.confirm()
        recreated.reconcile(scope: scope, taskID: "task", online: true)
        for _ in 0..<200 {
            if recreated.submissionState == .confirmed { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(recreated.submissionState == .confirmed)
        #expect(await repository.writes == 1)
    }
    @Test func redirectsCannotReplayAcademicPost() {
        let url = URL(string: "https://example.invalid/submit")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: request)
        for status in [307, 308] {
            let redirect = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            var accepted: URLRequest?
            TeacherWriteRedirectGuard.shared.urlSession(session, task: task, willPerformHTTPRedirection: redirect,
                                                         newRequest: request) { accepted = $0 }
            #expect(accepted == nil)
        }
        session.invalidateAndCancel()
    }
}

private final class MemoryStudentTaskWriteStore: StudentTaskWriteStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys = Set<StudentTaskWriteKey>()
    func contains(_ key: StudentTaskWriteKey) throws -> Bool { lock.withLock { keys.contains(key) } }
    func claim(_ key: StudentTaskWriteKey) throws -> Bool { lock.withLock { keys.insert(key).inserted } }
    func remove(_ key: StudentTaskWriteKey) throws { _ = lock.withLock { keys.remove(key) } }
}

private actor SubmissionTestRepository: StudentTasksRepository {
    private(set) var writes = 0
    private var confirmed = false
    func confirm() { confirmed = true }
    func years(schoolID: String) async throws -> [StudentTaskYear] { [StudentTaskYear(id: "year", name: "Year", isCurrent: true)] }
    func list(schoolID: String, yearID: String) async throws -> [StudentTaskSummary] {
        [StudentTaskSummary(id: "task", title: "Example", dueAt: nil, subjectName: "Math", status: "PENDING")]
    }
    func detail(schoolID: String, yearID: String, taskID: String) async throws -> StudentTaskDetail {
        StudentTaskDetail(id: taskID, title: "Example", description: nil, dueAt: nil, subjectName: "Math",
                          status: confirmed ? "SUBMITTED" : "PENDING", periodClosed: false)
    }
    func submit(schoolID: String, yearID: String, taskID: String, content: String) async throws -> StudentTaskSubmissionReceipt {
        writes += 1
        throw HTTPClientError.timedOut
    }
}
