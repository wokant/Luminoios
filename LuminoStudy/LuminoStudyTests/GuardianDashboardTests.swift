import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct GuardianDashboardTests {
    @Test
    func repositoryUsesExplicitStudentAndInstitutionContext() async throws {
        let body = Self.dashboardJSON(studentID: "synthetic-child")
        let http = GuardianDashboardRecordingHTTPClient(body: body)
        let repository = GuardianDashboardRemoteRepository(httpClient: http, authenticationRepository: GuardianDashboardTestAuthenticationRepository())

        let response = try await repository.load(schoolID: "synthetic-school", studentID: "synthetic-child")

        #expect(response.student.studentID == "synthetic-child")
        let request = await http.request
        #expect(request?.path == "guardian-portal/mobile/dashboard")
        #expect(request?.headers["X-School-Id"] == "synthetic-school")
        #expect(request?.queryItems == [URLQueryItem(name: "studentId", value: "synthetic-child")])
        #expect(request?.bearerToken == "synthetic-access-token")
    }

    @Test
    func repositoryRejectsResponseForDifferentChild() async {
        let http = GuardianDashboardRecordingHTTPClient(body: Self.dashboardJSON(studentID: "other-child"))
        let repository = GuardianDashboardRemoteRepository(httpClient: http, authenticationRepository: GuardianDashboardTestAuthenticationRepository())

        do {
            _ = try await repository.load(schoolID: "synthetic-school", studentID: "synthetic-child")
            Issue.record("Expected the response child mismatch to be rejected")
        } catch let error as HTTPClientError {
            if case .decoding = error { } else { Issue.record("Expected a decoding error for mismatched child") }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func revokedChildFailsClosedAndDoesNotRetainPreviousDashboard() async {
        let repository = GuardianDashboardScenarioRepository()
        let viewModel = GuardianDashboardViewModel(repository: repository)

        viewModel.load(profileID: "guardian-a", schoolID: "school-a", studentID: "child-a")
        await waitForState(.content(Self.dashboard(studentID: "child-a")), in: viewModel)
        #expect(viewModel.state == .content(Self.dashboard(studentID: "child-a")))

        viewModel.load(profileID: "guardian-a", schoolID: "school-a", studentID: "revoked-child")
        await waitForState(.error, in: viewModel)

        #expect(viewModel.state == .error)
        #expect(viewModel.visibleState(profileID: "guardian-a", schoolID: "school-a", studentID: "child-a") == .idle)
    }

    @Test
    func staleChildResponseCannotReplaceNewSelectionAndClearRemovesState() async {
        let repository = GuardianDashboardSuspendedRepository()
        let viewModel = GuardianDashboardViewModel(repository: repository)
        viewModel.load(profileID: "guardian-a", schoolID: "school-a", studentID: "child-a")
        await repository.waitForRequestCount(1)
        viewModel.load(profileID: "guardian-a", schoolID: "school-a", studentID: "child-b")
        await repository.waitForRequestCount(2)
        await repository.resolve(studentID: "child-b", with: Self.dashboard(studentID: "child-b"))
        await Task.yield()
        await repository.resolve(studentID: "child-a", with: Self.dashboard(studentID: "child-a"))
        await Task.yield()

        #expect(viewModel.state == .content(Self.dashboard(studentID: "child-b")))
        viewModel.clear()
        #expect(viewModel.state == .idle)
        #expect(viewModel.visibleState(profileID: "guardian-a", schoolID: "school-a", studentID: "child-b") == .idle)
    }

    private static func dashboard(studentID: String) -> GuardianMobileDashboard {
        GuardianMobileDashboard(
            student: GuardianDashboardStudent(studentID: studentID, firstName: "Synthetic", lastName: "Child"),
            enrollment: GuardianDashboardEnrollment(
                academicYear: GuardianDashboardAcademicYear(id: "year", name: "2026", isCurrent: true),
                classroom: GuardianDashboardClassroom(name: "9A", gradeLevel: "9")
            ),
            summary: [GuardianDashboardPeriodSummary(periodID: "period", period: "Term 1", weightedAverage: "90.00")]
        )
    }

    private static func dashboardJSON(studentID: String) -> String {
        """
        {"student":{"studentId":"\(studentID)","firstName":"Synthetic","lastName":"Child"},"enrollment":{"academicYear":{"id":"year","name":"2026","isCurrent":true},"classroom":{"name":"9A","gradeLevel":"9"}},"summary":[{"periodId":"period","period":"Term 1","weightedAverage":"90.00"}]}
        """
    }

    private func waitForState(_ expected: GuardianDashboardState, in viewModel: GuardianDashboardViewModel) async {
        for _ in 0..<100 {
            if viewModel.state == expected { return }
            await Task.yield()
        }
    }
}

private actor GuardianDashboardRecordingHTTPClient: HTTPClient {
    private let body: Data
    private(set) var request: APIRequest?

    init(body: String) { self.body = Data(body.utf8) }

    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        self.request = request
        return try JSONDecoder().decode(type, from: body)
    }

    func send(_ request: APIRequest) async throws { self.request = request }
}

private actor GuardianDashboardScenarioRepository: GuardianDashboardRepository {
    func load(schoolID: String, studentID: String) async throws -> GuardianMobileDashboard {
        if studentID == "revoked-child" { throw HTTPClientError.http(statusCode: 403, error: nil) }
        return GuardianMobileDashboard(
            student: GuardianDashboardStudent(studentID: studentID, firstName: "Synthetic", lastName: "Child"),
            enrollment: GuardianDashboardEnrollment(
                academicYear: GuardianDashboardAcademicYear(id: "year", name: "2026", isCurrent: true),
                classroom: GuardianDashboardClassroom(name: "9A", gradeLevel: "9")
            ),
            summary: [GuardianDashboardPeriodSummary(periodID: "period", period: "Term 1", weightedAverage: "90.00")]
        )
    }
}

private actor GuardianDashboardSuspendedRepository: GuardianDashboardRepository {
    private var continuations: [String: CheckedContinuation<GuardianMobileDashboard, Error>] = [:]
    private var requestCount = 0
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func load(schoolID _: String, studentID: String) async throws -> GuardianMobileDashboard {
        requestCount += 1
        resumeWaiters()
        return try await withCheckedThrowingContinuation { continuations[studentID] = $0 }
    }

    func waitForRequestCount(_ expected: Int) async {
        if requestCount >= expected { return }
        await withCheckedContinuation { waiters.append((expected, $0)) }
    }

    func resolve(studentID: String, with dashboard: GuardianMobileDashboard) {
        continuations.removeValue(forKey: studentID)?.resume(returning: dashboard)
    }

    private func resumeWaiters() {
        let ready = waiters.filter { $0.0 <= requestCount }
        waiters.removeAll { $0.0 <= requestCount }
        ready.forEach { $0.1.resume() }
    }
}

private struct GuardianDashboardTestAuthenticationRepository: AuthenticationRepository {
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
