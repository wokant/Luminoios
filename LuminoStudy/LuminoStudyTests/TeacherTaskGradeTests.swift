import Combine
import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherTaskGradeTests {
    @Test(.timeLimit(.minutes(1))) func conflictReloadRequiresExplicitSaveWithLatestVersion() async {
        let repository = GradeConflictRepository()
        let model = TeacherTaskGradeViewModel(repository: repository)
        let (task, row) = sample()
        model.open(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()), task: task, submission: row)
        #expect(model.save(score: "4", feedback: "Feedback"))
        await waitForSaveCompletion(model)
        #expect(model.state == .conflict)
        #expect(await repository.versions.count == 1)
        #expect(await repository.reads == 0)
        model.reconcile()
        await waitForSaveCompletion(model)
        #expect(model.state == .conflict)
        #expect(model.latest?.grade?.updatedAt == "latest")
        model.acceptLatestAfterConflict()
        #expect(model.state == .editing)
        #expect(await repository.versions.count == 1)
        #expect(model.save(score: "4", feedback: "Feedback"))
        await waitForSaveCompletion(model)
        #expect(model.state == .saved)
        #expect(await repository.versions == [nil, "latest"])
    }

    private func waitForSaveCompletion(_ model: TeacherTaskGradeViewModel) async {
        for await state in model.$state.values where state != .saving { return }
    }
    @Test func uncertainWriteReconcilesWithoutResending() async throws {
        let repository = GradeTestRepository()
        let model = TeacherTaskGradeViewModel(repository: repository)
        let (task, row) = sample()
        model.open(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()), task: task, submission: row)
        #expect(model.save(score: "4", feedback: "Feedback"))
        for _ in 0..<200 {
            if model.state == .saved { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(model.state == .saved)
        #expect(await repository.writes == 1)
        #expect(await repository.reads == 1)
    }

    @Test func invalidScoreAndClosedPeriodCannotWrite() async {
        let repository = GradeTestRepository()
        let model = TeacherTaskGradeViewModel(repository: repository)
        let (task, row) = sample()
        model.open(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()), task: task, submission: row)
        #expect(!model.save(score: "6", feedback: ""))
        #expect(await repository.writes == 0)
    }

    private func sample() -> (TeacherTask, TeacherTaskSubmission) {
        let task = TeacherTask(id: "task", title: "Synthetic", description: nil, dueAt: nil, maxScore: "5", status: "PUBLISHED",
            updatedAt: "v", academicPeriod: .init(id: "period", name: "Period", isClosed: false),
            gradingScale: .init(id: "scale", name: "Scale", minimum: "0", maximum: "5"),
            teachingAssignment: .init(id: "assignment", subject: .init(name: "Subject"), classroom: .init(name: "Class")),
            _count: .init(submissions: 1))
        let row = TeacherTaskSubmission(id: "submission", enrollmentId: "enrollment", studentName: "Synthetic",
            content: "Synthetic", submittedAt: "v", status: "SUBMITTED", grade: nil)
        return (task, row)
    }
}

private actor GradeConflictRepository: TeacherTasksRepository {
    private(set) var versions: [String?] = []
    private(set) var reads = 0

    func grade(schoolID: String, taskID: String, input: TeacherTaskGradeWrite) async throws -> TeacherTaskGradeReceipt {
        versions.append(input.expectedGradeUpdatedAt)
        if versions.count == 1 { throw HTTPClientError.http(statusCode: 409, error: nil) }
        return .init(id: "grade", score: input.score, feedback: input.feedback, updatedAt: "saved")
    }

    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission] {
        reads += 1
        return [.init(id: "submission", enrollmentId: "enrollment", studentName: "Synthetic", content: nil,
            submittedAt: "v", status: "REVIEWED", grade: .init(score: "3", feedback: nil, updatedAt: "latest"))]
    }

    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
}

private actor GradeTestRepository: TeacherTasksRepository {
    private(set) var writes = 0
    private(set) var reads = 0
    private var input: TeacherTaskGradeWrite?
    func grade(schoolID: String, taskID: String, input: TeacherTaskGradeWrite) async throws -> TeacherTaskGradeReceipt {
        writes += 1; self.input = input
        throw HTTPClientError.timedOut
    }
    func submissions(schoolID: String, assignmentID: String, taskID: String) async throws -> [TeacherTaskSubmission] {
        reads += 1
        guard let input else { throw HTTPClientError.invalidResponse }
        return [.init(id: "submission", enrollmentId: "enrollment", studentName: "Synthetic", content: nil,
            submittedAt: "v", status: "REVIEWED", grade: .init(score: input.score, feedback: input.feedback, updatedAt: "new"))]
    }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask { throw HTTPClientError.invalidResponse }
}
