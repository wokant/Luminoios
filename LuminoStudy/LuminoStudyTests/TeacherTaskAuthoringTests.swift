import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherTaskAuthoringTests {
    @Test func initializesAvailableSelectionsAndPreservesChoices() {
        let options = TeacherTaskOptions(
            periods: [.init(id: "closed", name: "Closed", isClosed: true),
                      .init(id: "first", name: "First", isClosed: false),
                      .init(id: "second", name: "Second", isClosed: false)],
            scales: [.init(id: "a", name: "A", minimum: "0", maximum: "5"),
                     .init(id: "b", name: "B", minimum: "0", maximum: "10")])
        let initial = TeacherTaskAuthoringValidation.selection(periodID: "", scaleID: "", options: options)
        #expect(initial.period == "first")
        #expect(initial.scale == "a")
        let chosen = TeacherTaskAuthoringValidation.selection(periodID: "second", scaleID: "b", options: options)
        #expect(chosen.period == "second")
        #expect(chosen.scale == "b")
        #expect(TeacherTaskAuthoringValidation.isValid(title: "Task", description: "", dueAt: nil,
            maxScore: "8", periodID: chosen.period, scaleID: chosen.scale, options: options))
        #expect(!TeacherTaskAuthoringValidation.isValid(title: "Task", description: "", dueAt: nil,
            maxScore: "8", periodID: "closed", scaleID: "a", options: options))
    }

    @Test func emptyOptionsCannotBeSubmitted() {
        let options = TeacherTaskOptions(periods: [], scales: [])
        let selection = TeacherTaskAuthoringValidation.selection(periodID: "", scaleID: "", options: options)
        #expect(selection.period.isEmpty && selection.scale.isEmpty)
        #expect(!TeacherTaskAuthoringValidation.isValid(title: "Task", description: "", dueAt: nil,
            maxScore: "5", periodID: selection.period, scaleID: selection.scale, options: options))
    }

    @Test func timeoutReconcilesWithoutResending() async throws {
        let repository = AuthoringTestRepository()
        let model = TeacherTaskAuthoringViewModel(repository: repository)
        model.open(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()), task: nil)
        try await waitUntil { model.state == .editing }
        model.save(title: "Task", description: "Instructions", dueAt: nil, maxScore: "5", periodID: "period", scaleID: "scale", publish: false)
        try await waitUntil { if case .saved = model.state { true } else { false } }
        #expect(await repository.writes == 1)
        #expect(await repository.reads == 1)
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CancellationError()
    }
}

private actor AuthoringTestRepository: TeacherTasksRepository {
    private(set) var writes = 0
    private(set) var reads = 0
    private var created: TeacherTask?
    func options(schoolID: String, assignmentID: String) async throws -> TeacherTaskOptions {
        .init(periods: [.init(id: "period", name: "Period", isClosed: false)],
              scales: [.init(id: "scale", name: "Scale", minimum: "0", maximum: "5")])
    }
    func create(schoolID: String, input: TeacherTaskCreate) async throws -> TeacherTask {
        writes += 1
        created = .init(id: input.requestId, title: input.title, description: input.description, dueAt: input.dueAt,
            maxScore: input.maxScore, status: "DRAFT", updatedAt: "version",
            academicPeriod: .init(id: "period", name: "Period", isClosed: false),
            gradingScale: .init(id: "scale", name: "Scale", minimum: "0", maximum: "5"),
            teachingAssignment: .init(id: input.teachingAssignmentId, subject: .init(name: "Subject"), classroom: .init(name: "Class")),
            _count: .init(submissions: 0))
        throw HTTPClientError.timedOut
    }
    func detail(schoolID: String, assignmentID: String, taskID: String) async throws -> TeacherTask {
        reads += 1
        guard let created else { throw HTTPClientError.invalidResponse }
        return created
    }
    func list(schoolID: String, assignmentID: String) async throws -> [TeacherTask] { [] }
}
