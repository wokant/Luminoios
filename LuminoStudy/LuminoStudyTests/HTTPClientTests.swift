import Foundation
import Testing
@testable import LuminoStudy

@MainActor
@Suite(.serialized)
struct HTTPClientTests {
    @Test func urlSessionClientBuildsJSONBearerRequestAndDecodesMobileLogin() async throws {
        StubURLProtocol.setResponse(
            statusCode: 200,
            body: #"{"accessToken":"access-synthetic","refreshToken":"refresh-synthetic","expiresIn":"900s","sessionScope":"MOBILE"}"#
        )
        let client = makeClient()
        let body = Data(#"{"email":"student@example.edu","password":"synthetic-password"}"#.utf8)
        let response = try await client.send(
            APIRequest(path: "auth/mobile/login", method: .post, body: body),
            as: MobileLoginResponseDTO.self
        )

        let request = try #require(StubURLProtocol.lastRequest())
        #expect(request.url?.absoluteString == "http://127.0.0.1:3213/api/v1/auth/mobile/login")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(response.sessionScope == .mobile)
        #expect(response.expiresIn == "900s")
    }

    @Test func clientAttachesBearerHeaderWithoutLoggingOrChangingBody() async throws {
        StubURLProtocol.setResponse(statusCode: 204, body: "")
        let client = makeClient()
        let requestBody = Data(#"{"refreshToken":"refresh-synthetic"}"#.utf8)
        try await client.send(
            APIRequest(
                path: "auth/logout",
                method: .post,
                body: requestBody,
                bearerToken: "access-synthetic"
            )
        )

        let request = try #require(StubURLProtocol.lastRequest())
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access-synthetic")
        #expect(StubURLProtocol.lastRequestBody() == requestBody)
    }

    @Test func genericHeadersCannotOverrideCanonicalBearerAuthorization() async throws {
        StubURLProtocol.setResponse(statusCode: 204, body: "")

        try await makeClient().send(
            APIRequest(
                path: "student-portal/dashboard",
                method: .get,
                bearerToken: "access-synthetic",
                headers: ["authorization": "Bearer attacker-synthetic", "X-School-Id": "school-synthetic"]
            )
        )

        let request = try #require(StubURLProtocol.lastRequest())
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access-synthetic")
        #expect(request.value(forHTTPHeaderField: "X-School-Id") == "school-synthetic")
    }

    @Test func mobileLogoutUsesRefreshBodyAndNeverRequiresBearer() async throws {
        StubURLProtocol.setResponse(statusCode: 204, body: "")
        let service = MobileAuthRemoteService(httpClient: makeClient())

        try await service.mobileLogout(refreshToken: "refresh-synthetic")

        let request = try #require(StubURLProtocol.lastRequest())
        #expect(request.url?.path == "/api/v1/auth/mobile/logout")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(StubURLProtocol.lastRequestBody() == Data(#"{"refreshToken":"refresh-synthetic"}"#.utf8))
    }

    @Test func errorEnvelopeSupportsStringArrayAndObjectMessages() async throws {
        let samples = [
            #"{"statusCode":400,"message":"invalid request","path":"/auth/mobile/login","timestamp":"2026-11-29T00:00:00.000Z"}"#,
            #"{"statusCode":400,"message":["email is invalid","password is too short"],"path":"/auth/mobile/login","timestamp":"2026-11-29T00:00:00.000Z"}"#,
            #"{"statusCode":400,"message":{"email":"invalid"},"path":"/auth/mobile/login","timestamp":"2026-11-29T00:00:00.000Z"}"#
        ]

        for sample in samples {
            StubURLProtocol.setResponse(statusCode: 400, body: sample)
            do {
                let _: MobileLoginResponseDTO = try await makeClient().send(
                    APIRequest(path: "auth/mobile/login", method: .post, body: Data("{}".utf8)),
                    as: MobileLoginResponseDTO.self
                )
                Issue.record("400 response should throw a typed HTTP error")
            } catch let error as HTTPClientError {
                guard case .http(let status, let envelope) = error else {
                    Issue.record("Expected a typed HTTP status error")
                    continue
                }
                #expect(status == 400)
                #expect(envelope?.statusCode == 400)
                #expect(envelope?.path == "/auth/mobile/login")
            }
        }
    }

    @Test func releaseAndStagingRejectPlainHTTPWhileDevelopmentAllowsLoopbackOnly() throws {
        let localHTTP = try #require(URL(string: "http://127.0.0.1:3213/api/v1"))
        _ = try APIConfiguration(environment: .development, baseURL: localHTTP)

        let remoteHTTP = try #require(URL(string: "http://example.com/api/v1"))
        #expect(throws: APIConfiguration.ConfigurationError.insecureNonLocalEndpoint) {
            try APIConfiguration(environment: .development, baseURL: remoteHTTP)
        }
        #expect(throws: APIConfiguration.ConfigurationError.insecureEnvironment) {
            try APIConfiguration(environment: .staging, baseURL: localHTTP)
        }
        #expect(throws: APIConfiguration.ConfigurationError.insecureEnvironment) {
            try APIConfiguration(environment: .production, baseURL: localHTTP)
        }
    }

    @Test func developmentConfigurationDefaultsToDocumentedLocalBaseURL() throws {
        let configuration = try APIConfiguration.load(
            bundle: .main,
            environmentValues: ["LUMINO_API_ENVIRONMENT": "development"]
        )

        #expect(configuration.environment == .development)
        #expect(configuration.baseURL.absoluteString == "http://127.0.0.1:3213/api/v1")
        #expect(configuration.requestTimeout == 20)
        #expect(configuration.resourceTimeout == 45)
    }

    private func makeClient() -> URLSessionHTTPClient {
        let configuration = try! APIConfiguration(
            environment: .development,
            baseURL: URL(string: "http://127.0.0.1:3213/api/v1")!
        )
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [StubURLProtocol.self]
        return URLSessionHTTPClient(
            configuration: configuration,
            session: URLSession(configuration: sessionConfiguration)
        )
    }
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    private struct StubResponse {
        let statusCode: Int
        let body: Data
    }

    nonisolated(unsafe) private static let lock = NSLock()
    nonisolated(unsafe) private static var response = StubResponse(statusCode: 200, body: Data())
    nonisolated(unsafe) private static var request: URLRequest?
    nonisolated(unsafe) private static var requestBody: Data?

    static func setResponse(statusCode: Int, body: String) {
        lock.lock()
        response = StubResponse(statusCode: statusCode, body: Data(body.utf8))
        request = nil
        requestBody = nil
        lock.unlock()
    }

    static func lastRequest() -> URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return request
    }

    static func lastRequestBody() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return requestBody
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        let stub = Self.response
        Self.request = request
        Self.requestBody = Self.readBody(from: request)
        Self.lock.unlock()

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: stub.statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: HTTPClientError.invalidResponse)
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
