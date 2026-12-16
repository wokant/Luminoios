import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct GuardianTaskResultTests {
    @Test
    func taskResultUsesSelectedChildAndOnlyExposesGradeProjection() async throws {
        let http = GuardianAcademicRecordingHTTPClient(body: """
        {"id":"task-a","title":"Synthetic task","subjectName":"Math","status":"GRADED","maxScore":"5","submission":{"status":"GRADED","grade":{"score":"4","feedback":"Synthetic feedback","updatedAt":"2026-12-01T00:00:00Z"}}}
        """)
        let repository: any GuardianContentRepository = GuardianAcademicRemoteRepository(httpClient: http, authenticationRepository: GuardianAcademicTestAuthenticationRepository())
        let result = try await repository.loadTaskResult(schoolID: "school-a", studentID: "child-a", yearID: "year-a", taskID: "task-a")
        let request = await http.request
        #expect(result.submission?.grade?.score == "4")
        #expect(result.submission?.grade?.feedback == "Synthetic feedback")
        #expect(request?.path == "guardian-portal/mobile/children/child-a/task-details/task-a")
        #expect(request?.headers["X-School-Id"] == "school-a")
        #expect(request?.queryItems == [URLQueryItem(name: "academicYearId", value: "year-a")])
    }

    @Test
    func taskResultRejectsDifferentTask() async {
        let http = GuardianAcademicRecordingHTTPClient(body: """
        {"id":"other-task","title":"Synthetic task","subjectName":"Math","status":"PENDING","maxScore":"5","submission":null}
        """)
        let repository = GuardianAcademicRemoteRepository(httpClient: http, authenticationRepository: GuardianAcademicTestAuthenticationRepository())
        do {
            _ = try await repository.loadTaskResult(schoolID: "school-a", studentID: "child-a", yearID: "year-a", taskID: "task-a")
            Issue.record("Expected invalid response")
        } catch {
            #expect(error is HTTPClientError)
        }
    }

}

@MainActor
struct GuardianAcademicTests {
    @Test
    func guardianScheduleFormatsBackendIsoClockAsLocalizedWeekdayAndTime() {
        let wireValue = "1970-01-01T08:00:00.000Z"
        let utc = TimeZone(secondsFromGMT: 0) ?? .current
        let english = Locale(identifier: "en_US")
        let spanish = Locale(identifier: "es_CO")

        let englishTime = StudentDashboardFormatting.timeOrDateTime(wireValue, locale: english, includeDate: false, timeZone: utc)
        let spanishTime = StudentDashboardFormatting.timeOrDateTime(wireValue, locale: spanish, includeDate: false, timeZone: utc)
        let legacyClock = StudentDashboardFormatting.timeOrDateTime("08:00", locale: english, includeDate: false, timeZone: utc)
        let englishScheduleLine = "\(StudentDashboardFormatting.weekdayName(1, locale: english)) · \(englishTime)"
        let spanishScheduleLine = "\(StudentDashboardFormatting.weekdayName(1, locale: spanish)) · \(spanishTime)"

        #expect(englishScheduleLine.contains("Monday"))
        #expect(spanishScheduleLine.contains("lunes"))
        #expect(englishTime.contains("8:00"))
        #expect(spanishTime.contains("8:00"))
        #expect(!englishScheduleLine.contains("1970"))
        #expect(!spanishScheduleLine.contains("1970"))
        #expect(legacyClock == englishTime)
    }

    @Test
    func tasksUseMinimizedChildScopedContract() async throws {
        let http = GuardianAcademicRecordingHTTPClient(body: """
        [{"id":"task-a","title":"Synthetic task","dueAt":null,"subjectName":"Math","status":"OVERDUE"}]
        """)
        let repository = GuardianAcademicRemoteRepository(httpClient: http, authenticationRepository: GuardianAcademicTestAuthenticationRepository())
        let payload = try await repository.loadContent(feature: .tasks, schoolID: "school-a", studentID: "child-a", academicYearID: "year-a")
        let request = await http.request
        guard case let .tasks(response) = payload else { Issue.record("Expected tasks"); return }
        #expect(response.studentId == "child-a")
        #expect(response.academicYearId == "year-a")
        #expect(response.items.first?.studentStatus == "OVERDUE")
        #expect(request?.path == "guardian-portal/mobile/children/child-a/task-details")
        #expect(request?.headers["X-School-Id"] == "school-a")
        #expect(request?.queryItems == [URLQueryItem(name: "academicYearId", value: "year-a")])
    }

    @Test
    func subjectsRequestIncludesSelectedInstitutionChildAndAcademicYear() async throws {
        let http = GuardianAcademicRecordingHTTPClient(body: """
        {"studentId":"synthetic-child","academicYearId":"synthetic-year","items":[{"assignmentId":"synthetic-assignment","subjectId":"synthetic-subject","name":"Matemáticas","code":"MAT"}]}
        """)
        let repository = GuardianAcademicRemoteRepository(httpClient: http, authenticationRepository: GuardianAcademicTestAuthenticationRepository())

        let response = try await repository.loadSubjects(schoolID: "synthetic-school", studentID: "synthetic-child", academicYearID: "synthetic-year")
        let request = await http.request

        #expect(response.items.map(\.name) == ["Matemáticas"])
        #expect(request?.path == "guardian-portal/mobile/children/synthetic-child/subjects")
        #expect(request?.headers["X-School-Id"] == "synthetic-school")
        #expect(request?.queryItems == [URLQueryItem(name: "academicYearId", value: "synthetic-year")])
        #expect(request?.bearerToken == "synthetic-access-token")
    }

    @Test
    func subjectDetailRequestUsesTheSelectedAssignmentAndReturnsItsMinimalProjection() async throws {
        let http = GuardianAcademicRecordingHTTPClient(body: """
        {"studentId":"synthetic-child","academicYearId":"synthetic-year","assignmentId":"synthetic-assignment","subjectId":"synthetic-subject","name":"Matemáticas","code":"MAT","schedule":[{"dayOfWeek":1,"startsAt":"1970-01-01T08:00:00.000Z","endsAt":"1970-01-01T08:45:00.000Z","room":"Aula 9A"}]}
        """)
        let repository = GuardianAcademicRemoteRepository(httpClient: http, authenticationRepository: GuardianAcademicTestAuthenticationRepository())

        let detail = try await repository.loadSubjectDetail(
            schoolID: "synthetic-school", studentID: "synthetic-child", assignmentID: "synthetic-assignment", academicYearID: "synthetic-year"
        )
        let request = await http.request

        #expect(detail.name == "Matemáticas")
        #expect(detail.schedule.count == 1)
        #expect(detail.schedule.first?.startsAt == "1970-01-01T08:00:00.000Z")
        #expect(request?.path == "guardian-portal/mobile/children/synthetic-child/subjects/synthetic-assignment")
        #expect(request?.headers["X-School-Id"] == "synthetic-school")
        #expect(request?.queryItems == [URLQueryItem(name: "academicYearId", value: "synthetic-year")])
        #expect(request?.bearerToken == "synthetic-access-token")
    }

    @Test
    func subjectDetailViewModelHidesDataOutsideItsFullContextScope() async {
        let detail = GuardianAcademicSubjectDetail(
            studentID: "child-a", academicYearID: "year-a", assignmentID: "assignment-a", subjectID: "subject-a",
            name: "Synthetic Mathematics", code: "MAT", schedule: []
        )
        let viewModel = GuardianSubjectDetailViewModel(repository: GuardianSubjectDetailScenarioRepository(detail: detail))
        viewModel.load(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", assignmentID: "assignment-a", academicYearID: "year-a")
        await waitForDetailState(.emptySchedule(detail), in: viewModel)

        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", assignmentID: "assignment-a", academicYearID: "year-a") == .emptySchedule(detail))
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-b", studentID: "child-a", assignmentID: "assignment-a", academicYearID: "year-a") == .idle)
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-b", assignmentID: "assignment-a", academicYearID: "year-a") == .idle)
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", assignmentID: "assignment-b", academicYearID: "year-a") == .idle)
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", assignmentID: "assignment-a", academicYearID: "year-b") == .idle)
        viewModel.clear()
        #expect(viewModel.state == .idle)
    }

    @Test
    func subjectsResponseCannotCrossStudentOrAcademicYearScope() async {
        let repository = GuardianSubjectsScenarioRepository()
        let viewModel = GuardianSubjectsViewModel(repository: repository)
        viewModel.load(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a")
        await waitForSubjectState(.content([GuardianAcademicSubject(
            assignmentID: "assignment-a", subjectID: "subject-a", name: "Synthetic Mathematics", code: "MAT"
        )]), in: viewModel)

        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a") == .content([
            GuardianAcademicSubject(assignmentID: "assignment-a", subjectID: "subject-a", name: "Synthetic Mathematics", code: "MAT")
        ]))
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-b", academicYearID: "year-a") == .idle)
        viewModel.clear()
        #expect(viewModel.state == .idle)
    }

    @Test
    func guardianScheduleViewModelUsesSelectedContextAndDiscardsObsoleteChildResponse() async {
        let repository = GuardianScheduleControlledRepository()
        let viewModel = GuardianScheduleViewModel(repository: repository)

        viewModel.load(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a")
        await waitForScheduleRequest("child-a", in: repository)
        #expect(viewModel.state == .loading)

        viewModel.load(userID: "guardian-a", schoolID: "school-b", studentID: "child-b", academicYearID: "year-b")
        await waitForScheduleRequest("child-b", in: repository)

        let requests = await repository.requests
        #expect(requests == [
            GuardianScheduleRequest(schoolID: "school-a", studentID: "child-a", academicYearID: "year-a"),
            GuardianScheduleRequest(schoolID: "school-b", studentID: "child-b", academicYearID: "year-b")
        ])

        let childBItem = guardianScheduleItem(id: "schedule-b", assignmentID: "assignment-b", name: "Science")
        await repository.resolve(
            studentID: "child-b",
            with: GuardianAcademicScheduleResponse(studentID: "child-b", academicYearID: "year-b", items: [childBItem])
        )
        await waitForScheduleState(.content([childBItem]), in: viewModel)

        let obsoleteChildAItem = guardianScheduleItem(id: "schedule-a", assignmentID: "assignment-a", name: "Mathematics")
        await repository.resolve(
            studentID: "child-a",
            with: GuardianAcademicScheduleResponse(studentID: "child-a", academicYearID: "year-a", items: [obsoleteChildAItem])
        )
        for _ in 0..<20 { await Task.yield() }

        #expect(viewModel.state == .content([childBItem]))
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-b", studentID: "child-b", academicYearID: "year-b") == .content([childBItem]))
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a") == .idle)
        viewModel.clear()
        #expect(viewModel.state == .idle)
    }

    @Test
    func guardianScheduleViewModelMapsAnEmptyResponseToEmptyState() async {
        let repository = GuardianScheduleImmediateRepository(
            response: GuardianAcademicScheduleResponse(studentID: "child-a", academicYearID: "year-a", items: [])
        )
        let viewModel = GuardianScheduleViewModel(repository: repository)

        viewModel.load(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a")
        await waitForScheduleState(.empty, in: viewModel)

        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a") == .empty)
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "other-school", studentID: "child-a", academicYearID: "year-a") == .idle)
        viewModel.clear()
    }

    @Test
    func mismatchedBackendScopeFailsClosedInsteadOfShowingStaleData() async {
        let viewModel = GuardianSubjectsViewModel(repository: GuardianSubjectsMismatchedRepository())
        viewModel.load(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a")
        await waitForSubjectState(.error, in: viewModel)
        #expect(viewModel.state == .error)
        #expect(viewModel.visibleState(userID: "guardian-a", schoolID: "school-a", studentID: "child-a", academicYearID: "year-a") == .error)
    }

    private func waitForSubjectState(_ expected: GuardianSubjectsState, in viewModel: GuardianSubjectsViewModel) async {
        for _ in 0..<100 {
            if viewModel.state == expected { return }
            await Task.yield()
        }
    }

    private func waitForDetailState(_ expected: GuardianSubjectDetailState, in viewModel: GuardianSubjectDetailViewModel) async {
        for _ in 0..<100 {
            if viewModel.state == expected { return }
            await Task.yield()
        }
    }

    private func waitForScheduleRequest(_ studentID: String, in repository: GuardianScheduleControlledRepository) async {
        for _ in 0..<100 {
            if await repository.requests.contains(where: { $0.studentID == studentID }) { return }
            await Task.yield()
        }
    }

    private func waitForScheduleState(_ expected: GuardianScheduleState, in viewModel: GuardianScheduleViewModel) async {
        for _ in 0..<100 {
            if viewModel.state == expected { return }
            await Task.yield()
        }
    }
}

private struct GuardianScheduleRequest: Equatable, Sendable {
    let schoolID: String
    let studentID: String
    let academicYearID: String
}

private actor GuardianScheduleControlledRepository: GuardianScheduleRepository {
    private(set) var requests: [GuardianScheduleRequest] = []
    private var pending: [String: CheckedContinuation<GuardianAcademicScheduleResponse, any Error>] = [:]

    func loadSchedule(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicScheduleResponse {
        requests.append(GuardianScheduleRequest(schoolID: schoolID, studentID: studentID, academicYearID: academicYearID))
        return try await withCheckedThrowingContinuation { continuation in
            pending[studentID] = continuation
        }
    }

    func resolve(studentID: String, with response: GuardianAcademicScheduleResponse) {
        pending.removeValue(forKey: studentID)?.resume(returning: response)
    }
}

private actor GuardianScheduleImmediateRepository: GuardianScheduleRepository {
    private let response: GuardianAcademicScheduleResponse
    init(response: GuardianAcademicScheduleResponse) { self.response = response }

    func loadSchedule(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicScheduleResponse {
        response
    }
}

private func guardianScheduleItem(id: String, assignmentID: String, name: String) -> GuardianAcademicScheduleItem {
    GuardianAcademicScheduleItem(
        id: id,
        assignmentID: assignmentID,
        dayOfWeek: 1,
        startsAt: "1970-01-01T08:00:00.000Z",
        endsAt: "1970-01-01T08:45:00.000Z",
        room: "Synthetic room",
        subject: GuardianAcademicScheduleSubject(name: name)
    )
}

private actor GuardianAcademicRecordingHTTPClient: HTTPClient {
    private let body: Data
    private(set) var request: APIRequest?

    init(body: String) { self.body = Data(body.utf8) }

    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        self.request = request
        return try JSONDecoder().decode(type, from: body)
    }

    func send(_ request: APIRequest) async throws { self.request = request }
}

private actor GuardianSubjectsScenarioRepository: GuardianSubjectsRepository {
    func loadSubjects(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectsResponse {
        GuardianAcademicSubjectsResponse(studentID: studentID, academicYearID: academicYearID, items: [
            GuardianAcademicSubject(assignmentID: "assignment-a", subjectID: "subject-a", name: "Synthetic Mathematics", code: "MAT")
        ])
    }
}

private actor GuardianSubjectsMismatchedRepository: GuardianSubjectsRepository {
    func loadSubjects(schoolID: String, studentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectsResponse {
        GuardianAcademicSubjectsResponse(studentID: "other-child", academicYearID: "year-a", items: [])
    }
}

private actor GuardianSubjectDetailScenarioRepository: GuardianSubjectDetailRepository {
    let detail: GuardianAcademicSubjectDetail
    init(detail: GuardianAcademicSubjectDetail) { self.detail = detail }

    func loadSubjectDetail(schoolID: String, studentID: String, assignmentID: String, academicYearID: String) async throws -> GuardianAcademicSubjectDetail {
        detail
    }
}

private struct GuardianAcademicTestAuthenticationRepository: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func validAccessToken() async throws -> String { "synthetic-access-token" }
    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String { throw AuthenticationError.noActiveSession }
    func invalidateSession(ifAccessToken token: String) async throws { }
    func logout() async throws { }
    func logoutAll() async throws { }
}
