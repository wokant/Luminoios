import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherRecoveryTests {
    @Test func reloadAfterUncertainWriteOnlyReads() async throws {
        let repository = RecoveryAttendanceRepository()
        let model = TeacherAttendanceViewModel(repository: repository)
        let scope = TeacherAttendanceScope(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID())
        model.load(scope, date: "2026-01-01")
        try await waitUntil { if case .content = model.state { true } else { false } }
        model.save(enrollmentID: "enrollment", status: .present, note: nil)
        try await waitUntil { model.state == .uncertain }
        model.load(scope, date: "2026-01-01")
        try await waitUntil { model.state == .uncertain }
        #expect(await repository.writes == 1)
    }

    private func waitUntil(_ condition: @escaping @MainActor () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CancellationError()
    }
}

private actor RecoveryAttendanceRepository: TeacherAttendanceRepository {
    private(set) var writes = 0
    func load(schoolID: String, assignmentID: String, date: String) async throws -> TeacherAttendanceBook {
        .init(assignment: .init(id: assignmentID), date: date, writable: true, students: [
            .init(enrollmentId: "enrollment", student: .init(firstName: "Synthetic", lastName: "Student"), record: nil)
        ])
    }
    func save(schoolID: String, write: TeacherAttendanceWrite) async throws -> [TeacherAttendanceReceipt] {
        writes += 1
        throw HTTPClientError.timedOut
    }
}
