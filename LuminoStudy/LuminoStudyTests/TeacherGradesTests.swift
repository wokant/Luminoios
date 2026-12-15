import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherGradesTests {
    @Test func uncertainWriteIsReconciledWithoutResending() async throws {
        let repository = FakeTeacherGradesRepository()
        let model = TeacherGradesViewModel(repository: repository)
        model.load(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()))
        try await waitUntil { if case .content = model.state { true } else { false } }
        model.save(assessmentID: "assessment", enrollmentID: "enrollment", score: "4.5", comment: nil, reason: nil)
        try await waitUntil { if case .uncertain = model.state { true } else { false } }
        #expect(await repository.writes == 1)
        #expect(await repository.reads == 2)
    }

    @Test func invalidScoreCannotWrite() async throws {
        let repository = FakeTeacherGradesRepository()
        let model = TeacherGradesViewModel(repository: repository)
        model.load(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()))
        try await waitUntil { if case .content = model.state { true } else { false } }
        model.save(assessmentID: "assessment", enrollmentID: "enrollment", score: "9", comment: nil, reason: nil)
        #expect(await repository.writes == 0)
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CancellationError()
    }
}

private actor FakeTeacherGradesRepository: TeacherGradesRepository {
    private(set) var writes = 0
    private(set) var reads = 0

    func load(schoolID: String, assignmentID: String) async throws -> TeacherGradebook {
        reads += 1
        return TeacherGradebook(
            assignment: .init(id: assignmentID),
            periods: [.init(id: "period", name: "Synthetic", isClosed: false)],
            assessments: [.init(id: "assessment", name: "Synthetic", academicPeriodId: "period", maxScore: "5",
                                gradingScale: .init(minimum: "0", maximum: "5"))],
            students: [.init(enrollmentId: "enrollment", student: .init(firstName: "Synthetic", lastName: "Student"), grades: [])]
        )
    }

    func save(schoolID: String, write: TeacherGradeWrite) async throws -> TeacherGradeReceipt {
        writes += 1
        throw HTTPClientError.timedOut
    }
}
