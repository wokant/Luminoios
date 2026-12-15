import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct GuardianProgressTests {
    @Test
    func mismatchedResponseFailsClosed() async {
        let model = GuardianProgressViewModel(feature: .grades, repository: WrongGuardianProgressRepository())
        model.load(userID: "guardian", schoolID: "school", studentID: "child", yearID: "year")
        for _ in 0..<100 where model.state == .loading { await Task.yield() }
        #expect(model.state == .error)
        #expect(model.visibleState(userID: "other", schoolID: "school", studentID: "child", yearID: "year") == .idle)
    }

    @Test
    func clearingInvalidatesVisibleContext() async {
        let model = GuardianProgressViewModel(feature: .attendance, repository: WrongGuardianProgressRepository())
        model.load(userID: "guardian", schoolID: "school", studentID: "child", yearID: "year", periodID: "period")
        model.clear()
        await Task.yield()
        #expect(model.state == .idle)
        #expect(model.visibleState(userID: "guardian", schoolID: "school", studentID: "child", yearID: "year", periodID: "period") == .idle)
    }
}

private struct WrongGuardianProgressRepository: GuardianProgressRepository {
    func loadProgress(feature: GuardianProgressFeature, schoolID: String, studentID: String,
                      academicYearID: String, periodID: String?) async throws -> GuardianProgressPayload {
        .grades(GuardianGradesResponse(studentId: "other", academicYearId: academicYearID,
                                       periods: [], items: [], summary: []))
    }
}
