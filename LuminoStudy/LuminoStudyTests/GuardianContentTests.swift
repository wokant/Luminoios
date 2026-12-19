import Combine
import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct GuardianContentTests {
    @Test
    func mismatchedChildFailsClosed() async {
        let model = GuardianTasksViewModel(repository: WrongGuardianContentRepository())
        model.load(userID: "guardian", schoolID: "school", studentID: "child", yearID: "year")
        for _ in 0..<100 where model.state == .loading { await Task.yield() }
        #expect(model.state == .error)
        #expect(model.visibleState(userID: "other", schoolID: "school", studentID: "child", yearID: "year") == .idle)
    }

    @Test
    func clearingInvalidatesContext() async {
        let model = GuardianNewsViewModel(repository: WrongGuardianContentRepository())
        model.load(userID: "guardian", schoolID: "school", studentID: "child", yearID: "year")
        model.clear()
        await Task.yield()
        #expect(model.state == .idle)
    }
    @Test
    func eventSummaryRejectsPreviousChildAndYear() async {
        let repository = SuspendedGuardianContentRepository()
        let model = GuardianEventsViewModel(repository: repository)
        model.load(userID: "guardian", schoolID: "school", studentID: "a", yearID: "old")
        await repository.waitForRequest("a")
        model.load(userID: "guardian", schoolID: "school", studentID: "b", yearID: "current")
        await repository.waitForRequest("b")
        let current = GuardianContentPayload.events(GuardianContentResponse(
            studentId: "b", academicYearId: "current",
            items: [GuardianEventItem(id: "event-b", title: "Synthetic B", description: nil,
                                      startsAt: "2026-01-01", endsAt: "2026-01-02", location: nil)]
        ))
        await repository.complete("b", with: current)
        for await state in model.$state.values { if state == .content(current) { break } }
        await repository.complete("a", with: .events(GuardianContentResponse(studentId: "a", academicYearId: "old", items: [])))
        for _ in 0..<100 { await Task.yield() }
        #expect(model.visibleState(userID: "guardian", schoolID: "school", studentID: "b", yearID: "current") == .content(current))
        #expect(model.visibleState(userID: "guardian", schoolID: "school", studentID: "a", yearID: "old") == .idle)
        #expect(model.visibleState(userID: "guardian", schoolID: "school", studentID: "b", yearID: "old") == .idle)
        model.clear()
        #expect(model.state == .idle)
    }

}

private struct WrongGuardianContentRepository: GuardianContentRepository {
    func loadContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload {
        .tasks(GuardianContentResponse(studentId: "other", academicYearId: academicYearID, items: []))
    }
}

@MainActor
extension GuardianContentTests {
    @Test
    func suspendedResponseCannotReplaceSelectedChild() async {
        let repository = SuspendedGuardianContentRepository()
        let model = GuardianTasksViewModel(repository: repository)
        model.load(userID: "guardian", schoolID: "school", studentID: "child-a", yearID: "year")
        await repository.waitForRequest("child-a")
        model.load(userID: "guardian", schoolID: "school", studentID: "child-b", yearID: "year")
        await repository.waitForRequest("child-b")
        let current = GuardianContentPayload.tasks(GuardianContentResponse(
            studentId: "child-b", academicYearId: "year",
            items: [GuardianTaskItem(id: "task-b", title: "Synthetic B", dueAt: nil, subjectName: "Math", studentStatus: "PENDING")]
        ))
        await repository.complete("child-b", with: current)
        for await state in model.$state.values {
            if state == .content(current) { break }
        }
        #expect(model.state == .content(current))
        await repository.complete("child-a", with: .tasks(GuardianContentResponse(
            studentId: "child-a", academicYearId: "year",
            items: [GuardianTaskItem(id: "task-a", title: "Synthetic A", dueAt: nil, subjectName: "Math", studentStatus: "PENDING")]
        )))
        for _ in 0..<100 { await Task.yield() }
        #expect(model.state == .content(current))
        #expect(model.visibleState(userID: "guardian", schoolID: "school", studentID: "child-a", yearID: "year") == .idle)
        #expect(model.visibleState(userID: "other", schoolID: "school", studentID: "child-b", yearID: "year") == .idle)
        #expect(model.visibleState(userID: "guardian", schoolID: "other", studentID: "child-b", yearID: "year") == .idle)
    }
}

private actor SuspendedGuardianContentRepository: GuardianContentRepository {
    private var requests: [String: CheckedContinuation<GuardianContentPayload, any Error>] = [:]

    private var observers: [String: CheckedContinuation<Void, Never>] = [:]

    func loadContent(feature: GuardianContentFeature, schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianContentPayload {
        try await withCheckedThrowingContinuation {
            requests[studentID] = $0
            observers.removeValue(forKey: studentID)?.resume()
        }
    }

    func waitForRequest(_ student: String) async {
        if requests[student] != nil { return }
        await withCheckedContinuation { observers[student] = $0 }
    }

    func complete(_ student: String, with payload: GuardianContentPayload) {
        requests.removeValue(forKey: student)?.resume(returning: payload)
    }
}
