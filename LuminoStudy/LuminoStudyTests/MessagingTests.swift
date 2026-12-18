import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct MessagingTests {
    @Test func messagingSessionRejectsStorageAndRedirects() throws {
        let session = MobileAppDependencies.makeMessagingSession()
        defer { session.invalidateAndCancel() }
        let configuration = session.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        let guardDelegate = try #require(session.delegate as? FinanceRedirectGuard)
        let url = try #require(URL(string: "https://example.invalid/messages"))
        let request = URLRequest(url: url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil))
        guardDelegate.urlSession(session, task: session.dataTask(with: request),
                                 willPerformHTTPRedirection: response, newRequest: request) { redirected in
            #expect(redirected == nil)
        }
    }

    @Test func guardianListRequiresChildAndScopesRequest() async throws {
        let http = MessagingRecordingHTTP(#"{"items":[],"hasNext":false}"#)
        let repo = RemoteMessagingRepository(http: http, auth: MessagingTestAuth())
        do {
            _ = try await repo.list(role: .guardian, school: "school", student: nil, page: 1, archived: false)
            Issue.record("Missing child must be rejected")
        } catch {}
        #expect(await http.requests.isEmpty)
        _ = try await repo.list(role: .guardian, school: "school", student: "child", page: 2, archived: false)
        let request = try #require(await http.requests.last)
        #expect(request.path == "guardian-portal/messages/conversations")
        #expect(request.headers["X-School-Id"] == "school")
        #expect(request.queryItems == [.init(name: "page", value: "2"), .init(name: "studentId", value: "child")])
    }

    @Test func studentCannotCreateAndSendUsesScopedKey() async throws {
        let http = MessagingRecordingHTTP(#"{"id":"receipt"}"#)
        let repo = RemoteMessagingRepository(http: http, auth: MessagingTestAuth())
        do {
            _ = try await repo.create(role: .student, school: "school", student: nil, recipient: "invalid", subject: nil)
            Issue.record("Student creation must be rejected")
        } catch {}
        #expect(await http.requests.isEmpty)
        let id = "00000000-0000-0000-0000-000000000001"
        try await repo.send(role: .student, school: "school", id: id, body: " synthetic ", key: "key")
        let request = try #require(await http.requests.last)
        #expect(request.path == "student-portal/messages/\(id)/messages")
        #expect(request.method == .post)
        let body = try JSONDecoder().decode([String: String].self, from: #require(request.body))
        #expect(body == ["body": "synthetic", "clientMessageId": "key"])
    }
}

private actor MessagingRecordingHTTP: HTTPClient {
    let body: Data
    private(set) var requests: [APIRequest] = []
    init(_ body: String) { self.body = Data(body.utf8) }
    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        requests.append(request)
        return try JSONDecoder().decode(type, from: body)
    }
    func send(_ request: APIRequest) async throws { requests.append(request) }
}

private struct MessagingTestAuth: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func restoreSession() async throws -> AuthenticatedUserSnapshot? { nil }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func revalidateAuthorizedContext() async throws -> AuthenticatedUserSnapshot { throw AuthenticationError.noActiveSession }
    func validAccessToken() async throws -> String { "synthetic-token" }
    func refreshAccessToken(afterUnauthorizedAccessToken token: String) async throws -> String { throw AuthenticationError.noActiveSession }
    func invalidateSession(ifAccessToken token: String) async throws {}
    func logout() async throws {}
    func logoutAll() async throws {}
}

@MainActor
struct MessagingRecoveryTests {
    @Test func uncertainSendRefreshesWithoutResending() async {
        let repository = MessagingFailureFixture()
        let model = MessagingModel(repo: repository, role: .student, school: "school", student: nil)
        model.open("conversation")
        while model.busy { await Task.yield() }
        model.send("synthetic")
        while model.busy { await Task.yield() }
        #expect(model.uncertain)
        #expect(await repository.sends == 1)
        #expect(await repository.reads == 2)
        model.send("synthetic")
        #expect(await repository.sends == 1)
    }
}

private actor MessagingFailureFixture: MessagingRepository {
    private(set) var sends = 0
    private(set) var reads = 0
    func list(role: MessagingRole, school: String, student: String?, page: Int, archived: Bool) async throws -> ConversationPage {
        ConversationPage(items: [], hasNext: false)
    }
    func detail(role: MessagingRole, school: String, id: String) async throws -> ConversationDetail {
        reads += 1
        return ConversationDetail(id: id, subject: nil, messages: [])
    }
    func recipients(role: MessagingRole, school: String, student: String?) async throws -> [MessagePerson] { [] }
    func create(role: MessagingRole, school: String, student: String?, recipient: String, subject: String?) async throws -> ConversationDetail {
        throw HTTPClientError.invalidResponse
    }
    func send(role: MessagingRole, school: String, id: String, body: String, key: String) async throws {
        sends += 1
        throw HTTPClientError.invalidResponse
    }
    func archive(school: String, id: String, archived: Bool) async throws {}
}
