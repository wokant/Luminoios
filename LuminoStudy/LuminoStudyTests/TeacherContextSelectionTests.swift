import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherContextSelectionTests {
    @Test func selectsOnlyAuthorizedAssignments() async throws {
        let model = TeacherContextSelectionViewModel(repository: ImmediateTeacherRepository(assignments: [assignment("a")]))
        let generation = UUID()
        model.load(profileID: "teacher", schoolID: "school", contextGeneration: generation)
        try await waitUntil { model.state != .loading }
        model.select("foreign")
        #expect(model.state == .content([assignment("a")], selectedID: nil))
        model.select("a")
        #expect(model.state == .content([assignment("a")], selectedID: "a"))
        #expect(model.visibleState(profileID: "other", schoolID: "school", contextGeneration: generation) == .loading)
        #expect(model.visibleState(profileID: "teacher", schoolID: "school", contextGeneration: UUID()) == .loading)
        model.clearSelection()
        #expect(model.state == .content([assignment("a")], selectedID: nil))
    }

    @Test func discardsLateResponseAfterIdentityAndSchoolChange() async throws {
        let repository = SuspendedTeacherRepository()
        let model = TeacherContextSelectionViewModel(repository: repository)
        model.load(profileID: "first", schoolID: "first-school", contextGeneration: UUID())
        try await waitUntil { await repository.isWaiting("first-school") }
        let generation = UUID()
        model.load(profileID: "second", schoolID: "second-school", contextGeneration: generation)
        try await waitUntil { await repository.isWaiting("second-school") }
        await repository.complete("second-school", with: [assignment("second")])
        try await waitUntil { model.state != .loading }
        model.select("second")
        await repository.complete("first-school", with: [assignment("first")])
        await Task.yield()
        #expect(model.visibleState(profileID: "second", schoolID: "second-school", contextGeneration: generation)
            == .content([assignment("second")], selectedID: "second"))
        model.clear()
        #expect(model.state == .loading)
    }

    @Test func handlesEmptyAndConnectivityWithoutCachedData() async throws {
        let model = TeacherContextSelectionViewModel(repository: ImmediateTeacherRepository(assignments: []))
        model.load(profileID: "teacher", schoolID: "school", contextGeneration: UUID())
        try await waitUntil { model.state != .loading }
        #expect(model.state == .empty)
        let offline = TeacherContextSelectionViewModel(repository: OfflineTeacherRepository())
        offline.load(profileID: "teacher", schoolID: "school", contextGeneration: UUID())
        try await waitUntil { offline.state != .loading }
        #expect(offline.state == .connectionRequired)
    }

    private func waitUntil(_ condition: @escaping @MainActor () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CancellationError()
    }
}

private func assignment(_ id: String) -> TeacherAssignment {
    let reference = TeacherAssignment.Reference(id: "ref-\(id)", name: "Synthetic \(id)")
    return TeacherAssignment(id: id, academicYear: reference, classroom: reference, subject: reference)
}

private struct ImmediateTeacherRepository: TeacherContextRepository {
    let assignments: [TeacherAssignment]
    func load(schoolID: String) async throws -> [TeacherAssignment] { assignments }
}

private struct OfflineTeacherRepository: TeacherContextRepository {
    func load(schoolID: String) async throws -> [TeacherAssignment] { throw HTTPClientError.networkUnavailable }
}

private actor SuspendedTeacherRepository: TeacherContextRepository {
    private var pending: [String: CheckedContinuation<[TeacherAssignment], Never>] = [:]
    func load(schoolID: String) async throws -> [TeacherAssignment] {
        await withCheckedContinuation { pending[schoolID] = $0 }
    }
    func isWaiting(_ schoolID: String) -> Bool { pending[schoolID] != nil }
    func complete(_ schoolID: String, with assignments: [TeacherAssignment]) {
        pending.removeValue(forKey: schoolID)?.resume(returning: assignments)
    }
}
