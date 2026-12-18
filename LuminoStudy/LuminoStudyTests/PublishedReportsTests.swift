import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct PublishedReportsTests {
    @Test func privateBinaryRejectsUnauthorizedWrongTypeAndOversize() throws {
        func response(_ status: Int, _ mime: String, _ length: Int) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: URL(string: "https://example.test/private")!, statusCode: status,
                httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime, "Content-Length": String(length)]))
        }
        let types: Set<String> = ["application/pdf"]
        #expect(PrivateBinaryResponsePolicy.permits(try response(200, "application/pdf", 100), types: types))
        #expect(!PrivateBinaryResponsePolicy.permits(try response(403, "application/pdf", 100), types: types))
        #expect(!PrivateBinaryResponsePolicy.permits(try response(200, "text/html", 100), types: types))
        #expect(!PrivateBinaryResponsePolicy.permits(try response(200, "application/pdf", 5 * 1024 * 1024 + 1), types: types))
        #expect(!PrivateBinaryResponsePolicy.permits(try response(302, "application/pdf", 100), types: types))
    }

    @Test func guardianDetailUsesSelectedChildAndRejectsMismatch() async throws {
        let http = ReportsRecordingHTTP(body: """
        {"id":"report-a","version":1,"content":{"student":{"id":"other-child","firstName":"Synthetic","lastName":"Student"},"academicYear":{"id":"year","name":"Year"},"period":{"id":"period","name":"Period"},"classroom":{"id":"class","name":"Class"},"subjects":[]}}
        """)
        let repository = RemotePublishedReportsRepository(http: http, auth: ReportsTestAuthentication())
        do {
            _ = try await repository.detail(schoolID: "school-a", audience: .guardian(studentID: "child-a"), id: "report-a")
            Issue.record("A different child must be rejected")
        } catch {}
        let request = await http.request
        #expect(request?.path == "academic-reports/wards/child-a/publications/report-a")
        #expect(request?.headers["X-School-Id"] == "school-a")
    }

    @Test func studentListUsesOwnEndpointAndPage() async throws {
        let http = ReportsRecordingHTTP(body: #"{"items":[],"page":2,"pages":2}"#)
        let repository = RemotePublishedReportsRepository(http: http, auth: ReportsTestAuthentication())
        let result = try await repository.reports(schoolID: "school-a", audience: .student, page: 2)
        let request = await http.request
        #expect(result.items.isEmpty)
        #expect(request?.path == "academic-reports/me/publications")
        #expect(request?.queryItems == [URLQueryItem(name: "page", value: "2")])
    }
}

private actor ReportsRecordingHTTP: HTTPClient {
    let body: Data
    private(set) var request: APIRequest?
    init(body: String) { self.body = Data(body.utf8) }
    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response {
        self.request = request
        return try JSONDecoder().decode(type, from: body)
    }
    func send(_ request: APIRequest) async throws { self.request = request }
}

private struct ReportsTestAuthentication: AuthenticationRepository {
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
