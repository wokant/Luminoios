import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherAttendanceTests {
    @Test func uncertainWriteIsNeverResent() async throws {
        let repository = FakeTeacherAttendanceRepository()
        let model = TeacherAttendanceViewModel(repository: repository)
        let scope = TeacherAttendanceScope(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID())
        model.load(scope, date: "2026-01-01")
        try await waitUntil { if case .content = model.state { true } else { false } }
        model.save(enrollmentID: "enrollment", status: .present, note: nil)
        try await waitUntil { model.state == .uncertain }
        #expect(await repository.writes == 1)
        #expect(await repository.reads == 2)
    }

    @Test func closedPeriodCannotWrite() async throws {
        let repository = FakeTeacherAttendanceRepository(writable: false)
        let model = TeacherAttendanceViewModel(repository: repository)
        model.load(.init(profileID: "teacher", schoolID: "school", assignmentID: "assignment", generation: UUID()), date: "2026-01-01")
        try await waitUntil { if case .content = model.state { true } else { false } }
        model.save(enrollmentID: "enrollment", status: .present, note: nil)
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

private actor FakeTeacherAttendanceRepository: TeacherAttendanceRepository {
    let writable: Bool
    private(set) var writes = 0
    private(set) var reads = 0
    init(writable: Bool = true) { self.writable = writable }

    func load(schoolID: String, assignmentID: String, date: String) async throws -> TeacherAttendanceBook {
        reads += 1
        return .init(assignment: .init(id: assignmentID), date: date, writable: writable, students: [
            .init(enrollmentId: "enrollment", student: .init(firstName: "Synthetic", lastName: "Student"), record: nil)
        ])
    }
    func save(schoolID: String, write: TeacherAttendanceWrite) async throws -> [TeacherAttendanceReceipt] {
        writes += 1
        throw HTTPClientError.timedOut
    }
}
