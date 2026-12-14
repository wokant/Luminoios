import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct GuardianContextSelectionTests {
    @Test
    func repositoryUsesOnlyGuardianMobileContextEndpointAndActiveSchoolHeader() async throws {
        let http = GuardianRecordingHTTPClient(body: #"{"institution":{"id":"synthetic-school","name":"Synthetic School"},"children":[{"studentId":"synthetic-child","firstName":"Synthetic","lastName":"Child"}]}"#)
        let repository = GuardianContextRemoteRepository(
            httpClient: http,
            authenticationRepository: GuardianTestAuthenticationRepository()
        )

        let context = try await repository.load(schoolID: "synthetic-school")

        #expect(context.children.map(\.studentID) == ["synthetic-child"])
        let request = await http.request
        #expect(request?.path == "guardian-portal/mobile/context")
        #expect(request?.method == .get)
        #expect(request?.headers["X-School-Id"] == "synthetic-school")
        #expect(request?.bearerToken == "synthetic-access-token")
    }

    @Test
    func childSelectionExistsOnlyInCurrentMemoryStateAndClearsWithContext() async {
        let child = GuardianChild(studentID: "synthetic-child", firstName: "Synthetic", lastName: "Child")
        let context = GuardianMobileContext(
            institution: GuardianMobileInstitution(id: "synthetic-school", name: "Synthetic School"),
            children: [child]
        )
        let viewModel = GuardianContextSelectionViewModel(repository: ImmediateGuardianContextRepository(context: context))

        viewModel.load(profileID: "synthetic-guardian", schoolID: "synthetic-school")
        await Task.yield()
        viewModel.select(child)

        #expect(viewModel.state == .content(context, selectedChildID: child.studentID))
        viewModel.clear()
        #expect(viewModel.state == .loading)
    }

    @Test
    func staleResponseFromPreviousSchoolCannotReplaceCurrentContext() async {
        let repository = SuspendedGuardianContextRepository()
        let viewModel = GuardianContextSelectionViewModel(repository: repository)
        let first = context(schoolID: "synthetic-school-a", childID: "synthetic-child-a")
        let second = context(schoolID: "synthetic-school-b", childID: "synthetic-child-b")

        viewModel.load(profileID: "synthetic-guardian", schoolID: first.institution.id)
        await repository.waitForRequestCount(1)
        viewModel.load(profileID: "synthetic-guardian", schoolID: second.institution.id)
        await repository.waitForRequestCount(2)
        await repository.resolve(schoolID: second.institution.id, with: second)
        await Task.yield()
        await repository.resolve(schoolID: first.institution.id, with: first)
        await Task.yield()
        await Task.yield()

        #expect(viewModel.state == .content(second, selectedChildID: nil))
        viewModel.clear()
    }

    @Test
    func changingSchoolReplacesInstitutionAndChildrenAndClearsSelection() async {
        let first = context(schoolID: "synthetic-school-a", childID: "synthetic-child-a")
        let second = context(schoolID: "synthetic-school-b", childID: "synthetic-child-b")
        let repository = MappedGuardianContextRepository(contexts: [
            first.institution.id: first,
            second.institution.id: second
        ])
        let viewModel = GuardianContextSelectionViewModel(repository: repository)

        viewModel.load(profileID: "synthetic-guardian", schoolID: first.institution.id)
        await Task.yield()
        viewModel.select(first.children[0])
        #expect(viewModel.state == .content(first, selectedChildID: "synthetic-child-a"))

        viewModel.load(profileID: "synthetic-guardian", schoolID: second.institution.id)
        #expect(viewModel.visibleState(for: "synthetic-guardian", schoolID: second.institution.id) == .loading)
        await Task.yield()

        #expect(viewModel.state == .content(second, selectedChildID: nil))
        #expect(viewModel.visibleState(for: "synthetic-guardian", schoolID: first.institution.id) == .loading)
        if case let .content(current, selectedChildID) = viewModel.state {
            #expect(current.institution.id == "synthetic-school-b")
            #expect(current.children.map(\.studentID) == ["synthetic-child-b"])
            #expect(selectedChildID == nil)
        } else {
            Issue.record("Expected the newly authorized synthetic institution context")
        }
        viewModel.clear()
    }

    @Test
    func deniedSchoolAuthorizationDoesNotLeavePreviousContextVisible() async {
        let first = context(schoolID: "synthetic-school-a", childID: "synthetic-child-a")
        let repository = MappedGuardianContextRepository(
            contexts: [first.institution.id: first],
            deniedSchoolIDs: ["synthetic-school-revoked"]
        )
        let viewModel = GuardianContextSelectionViewModel(repository: repository)

        viewModel.load(profileID: "synthetic-guardian", schoolID: first.institution.id)
        await Task.yield()
        viewModel.select(first.children[0])
        #expect(viewModel.state == .content(first, selectedChildID: "synthetic-child-a"))

        viewModel.load(profileID: "synthetic-guardian", schoolID: "synthetic-school-revoked")
        #expect(viewModel.visibleState(for: "synthetic-guardian", schoolID: "synthetic-school-revoked") == .loading)
        await Task.yield()

        #expect(viewModel.state == .error)
        #expect(viewModel.visibleState(for: "synthetic-guardian", schoolID: "synthetic-school-revoked") == .error)
        #expect(viewModel.visibleState(for: "synthetic-guardian", schoolID: first.institution.id) == .loading)
        viewModel.clear()
    }

    @Test
    func identityChangeWithinSameSchoolHidesPreviousChildrenBeforeReload() async {
        let child = GuardianChild(studentID: "synthetic-child-a", firstName: "Synthetic", lastName: "Child")
        let context = GuardianMobileContext(
            institution: GuardianMobileInstitution(id: "synthetic-school", name: "Synthetic School"),
            children: [child]
        )
        let viewModel = GuardianContextSelectionViewModel(repository: ImmediateGuardianContextRepository(context: context))

        viewModel.load(profileID: "synthetic-guardian-a", schoolID: "synthetic-school")
        await Task.yield()
        #expect(viewModel.visibleState(for: "synthetic-guardian-a", schoolID: "synthetic-school") == .content(context, selectedChildID: nil))

        #expect(viewModel.visibleState(for: "synthetic-guardian-b", schoolID: "synthetic-school") == .loading)
        viewModel.load(profileID: "synthetic-guardian-b", schoolID: "synthetic-school")
        #expect(viewModel.visibleState(for: "synthetic-guardian-b", schoolID: "synthetic-school") == .loading)
        await Task.yield()
        #expect(viewModel.visibleState(for: "synthetic-guardian-b", schoolID: "synthetic-school") == .content(context, selectedChildID: nil))
        viewModel.clear()
        #expect(viewModel.visibleState(for: "synthetic-guardian-b", schoolID: "synthetic-school") == .loading)
    }

    private func context(schoolID: String, childID: String) -> GuardianMobileContext {
        GuardianMobileContext(
            institution: GuardianMobileInstitution(id: schoolID, name: "Synthetic School"),
            children: [GuardianChild(studentID: childID, firstName: "Synthetic", lastName: "Child")]
        )
    }
}

private actor GuardianRecordingHTTPClient: HTTPClient {
    private let body: Data
    private(set) var request: APIRequest?

    init(body: String) { self.body = Data(body.utf8) }

    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        self.request = request
        return try JSONDecoder().decode(type, from: body)
    }

    func send(_ request: APIRequest) async throws {
        self.request = request
    }
}

private struct GuardianTestAuthenticationRepository: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func validAccessToken() async throws -> String { "synthetic-access-token" }
    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String { throw AuthenticationError.noActiveSession }
    func invalidateSession(ifAccessToken token: String) async throws {}
    func logout() async throws {}
    func logoutAll() async throws {}
}

private struct ImmediateGuardianContextRepository: GuardianContextRepository {
    let context: GuardianMobileContext
    func load(schoolID: String) async throws -> GuardianMobileContext { context }
}

private struct MappedGuardianContextRepository: GuardianContextRepository {
    let contexts: [String: GuardianMobileContext]
    var deniedSchoolIDs: Set<String> = []

    func load(schoolID: String) async throws -> GuardianMobileContext {
        if deniedSchoolIDs.contains(schoolID) {
            throw HTTPClientError.http(statusCode: 403, error: nil)
        }
        guard let context = contexts[schoolID] else {
            throw HTTPClientError.invalidResponse
        }
        return context
    }
}

private actor SuspendedGuardianContextRepository: GuardianContextRepository {
    private var continuations: [String: CheckedContinuation<GuardianMobileContext, Never>] = [:]
    private var requestCount = 0
    private var countWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func load(schoolID: String) async throws -> GuardianMobileContext {
        requestCount += 1
        resumeCountWaiters()
        return await withCheckedContinuation { continuations[schoolID] = $0 }
    }

    func waitForRequestCount(_ expected: Int) async {
        if requestCount >= expected { return }
        await withCheckedContinuation { countWaiters.append((expected, $0)) }
    }

    func resolve(schoolID: String, with context: GuardianMobileContext) {
        continuations.removeValue(forKey: schoolID)?.resume(returning: context)
    }

    private func resumeCountWaiters() {
        let ready = countWaiters.filter { $0.0 <= requestCount }
        countWaiters.removeAll { $0.0 <= requestCount }
        ready.forEach { $0.1.resume() }
    }
}
