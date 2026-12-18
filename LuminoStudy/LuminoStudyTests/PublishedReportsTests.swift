import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct PublishedReportsTests {
    @Test func financeRejectsRedirects() throws {
        let url = try #require(URL(string: "https://example.test/finance"))
        let destination = try #require(URL(string: "https://other.example.test/finance"))
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302,
            httpVersion: "HTTP/1.1", headerFields: ["Location": destination.absoluteString]))
        var redirected = false
        FinanceRedirectGuard.shared.urlSession(session, task: task, willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: destination)) { request in redirected = request != nil }
        #expect(!redirected)
        task.cancel()
        session.invalidateAndCancel()
    }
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

@MainActor
struct GuardianFinanceTests {
    @Test func obligationsPreserveDecimalAndScopeFilters() async throws {
        let http = ReportsRecordingHTTP(body: #"{"data":[{"id":"charge","description":"Synthetic","originalAmount":"123456789.1234","balance":"0.10","currency":"COP","status":"PENDING","totalPaid":"1.00","totalAdjusted":"0.00","dueAt":null}],"page":2,"limit":20,"total":21}"#)
        let repo = RemoteGuardianFinanceRepository(http: http, auth: ReportsTestAuthentication())
        let result = try await repo.obligations(school: "school", student: "child", year: "year", status: "PENDING", page: 2)
        let request = await http.request
        #expect(result.data.first?.originalAmount == "123456789.1234")
        #expect(request?.path == "guardian-portal/finance/students/child/obligations")
        #expect(request?.headers["X-School-Id"] == "school")
        #expect(request?.queryItems == [URLQueryItem(name: "academicYearId", value: "year"), URLQueryItem(name: "status", value: "PENDING"), URLQueryItem(name: "page", value: "2")])
    }

    @Test func paymentDetailUsesChildAndRejectsEmptyContext() async throws {
        let http = ReportsRecordingHTTP(body: #"{"payment":{"id":"p","amount":"1.20","currency":"COP","paymentDate":"2026-01-01","status":"CONFIRMED","method":"CASH"},"allocations":[]}"#)
        let repo = RemoteGuardianFinanceRepository(http: http, auth: ReportsTestAuthentication())
        let result = try await repo.payment(school: "school", student: "child", id: "p")
        #expect(result.payment.amount == "1.20")
        #expect(await http.request?.path == "guardian-portal/finance/students/child/payments/p")
        do {
            _ = try await repo.payment(school: "", student: "child", id: "p")
            Issue.record("Empty school must be rejected")
        } catch {}
    }
}

private struct FinanceProjectionFixture: GuardianFinanceRepository {
    var duplicate = false
    func summary(school: String, student: String, year: String?) async throws -> FinanceSummary { throw HTTPClientError.invalidResponse }
    func obligations(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinanceObligation> {
        let row = FinanceObligation(id: page == 1 || duplicate ? "a" : "b", description: "Synthetic",
            originalAmount: "123456789.12", balance: "0.10", currency: page == 1 ? "COP" : "USD",
            status: page == 1 ? "OVERDUE" : "PENDING", totalPaid: "0.20", totalAdjusted: "0.00", dueAt: nil)
        return FinancePage(data: [row], page: page, limit: 1, total: 2)
    }
    func payments(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinancePayment> { throw HTTPClientError.invalidResponse }
    func obligation(school: String, student: String, id: String) async throws -> FinanceObligationDetail { throw HTTPClientError.invalidResponse }
    func payment(school: String, student: String, id: String) async throws -> FinancePaymentDetail { throw HTTPClientError.invalidResponse }
}
extension GuardianFinanceTests {
    @Test func totalsSeparateCurrenciesAndRejectDuplicatePages() async throws {
        let totals = try await financeCurrencyTotals(repository: FinanceProjectionFixture(), school: "s", student: "c", year: "y")
        #expect(totals.map(\.id) == ["COP", "USD"])
        #expect(totals[0].overdue == Decimal(string: "0.10"))
        #expect(totals[1].obligations == Decimal(string: "123456789.12"))
        do {
            _ = try await financeCurrencyTotals(repository: FinanceProjectionFixture(duplicate: true), school: "s", student: "c", year: "y")
            Issue.record("Duplicate pages must be rejected")
        } catch {}
    }
}
