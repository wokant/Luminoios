import Foundation
#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
import Security
#endif

#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
nonisolated private final class UITestTLSBridgeConfiguration: @unchecked Sendable {
    let host: String
    let port: Int
    let certificate: SecCertificate
    let secret: String

    init?(environment: [String: String], baseURL: URL) {
        guard ProcessInfo.processInfo.arguments.contains("--lumino-ui-test-tls-bridge"),
              baseURL.scheme?.lowercased() == "https",
              let configuredHost = environment["LUMINO_UI_TEST_TLS_HOST"],
              let configuredPort = Int(environment["LUMINO_UI_TEST_TLS_PORT"] ?? ""),
              (1...65_535).contains(configuredPort),
              let encodedPEM = environment["LUMINO_UI_TEST_TLS_CA_PEM_BASE64"],
              let pemData = Data(base64Encoded: encodedPEM),
              let pem = String(data: pemData, encoding: .utf8),
              let secret = environment["LUMINO_UI_TEST_BRIDGE_TOKEN"],
              secret.range(of: #"^[A-Za-z0-9_-]{43,}$"#, options: .regularExpression) != nil else {
            return nil
        }

        let normalizedHost = Self.normalizeHost(configuredHost)
        guard !normalizedHost.isEmpty,
              Self.normalizeHost(baseURL.host ?? "") == normalizedHost,
              baseURL.port == configuredPort,
              let der = Self.certificateDER(fromPEM: pem),
              let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            return nil
        }

        host = normalizedHost
        port = configuredPort
        self.certificate = certificate
        self.secret = secret
    }

    func allows(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && Self.normalizeHost(url.host ?? "") == host
            && url.port == port
    }

    static func normalizeHost(_ host: String) -> String {
        host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
    }

    private static func certificateDER(fromPEM pem: String) -> Data? {
        let begin = "-----BEGIN CERTIFICATE-----"
        let end = "-----END CERTIFICATE-----"
        guard let beginRange = pem.range(of: begin),
              let endRange = pem.range(of: end, range: beginRange.upperBound..<pem.endIndex) else { return nil }
        let base64 = pem[beginRange.upperBound..<endRange.lowerBound].filter { !$0.isWhitespace }
        return Data(base64Encoded: String(base64))
    }
}

nonisolated private final class UITestTLSBridgeTrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let bridge: UITestTLSBridgeConfiguration

    init(bridge: UITestTLSBridgeConfiguration) {
        self.bridge = bridge
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              UITestTLSBridgeConfiguration.normalizeHost(challenge.protectionSpace.host) == bridge.host,
              challenge.protectionSpace.port == bridge.port,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        guard SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, bridge.host as CFString)) == errSecSuccess,
              SecTrustSetAnchorCertificates(trust, [bridge.certificate] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        guard SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        var trustError: CFError?
        guard SecTrustEvaluateWithError(trust, &trustError) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}
#endif

nonisolated enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case patch = "PATCH"
}

nonisolated struct APIRequest: Sendable {
    let path: String
    let method: HTTPMethod
    let body: Data?
    let bearerToken: String?
    let headers: [String: String]
    let queryItems: [URLQueryItem]

    init(
        path: String,
        method: HTTPMethod,
        body: Data? = nil,
        bearerToken: String? = nil,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = []
    ) {
        self.path = path
        self.method = method
        self.body = body
        self.bearerToken = bearerToken
        self.headers = headers
        self.queryItems = queryItems
    }
}

nonisolated protocol HTTPClient: Sendable {
    func send<Response: Decodable & Sendable>(_ request: APIRequest, as type: Response.Type) async throws -> Response
    func send(_ request: APIRequest) async throws
}

nonisolated struct URLSessionHTTPClient: HTTPClient {
    private let configuration: APIConfiguration
    private let session: URLSession
#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
    private let testBridge: UITestTLSBridgeConfiguration?
    private let testBridgeTrustDelegate: UITestTLSBridgeTrustDelegate?
#endif

    init(configuration: APIConfiguration, session: URLSession? = nil) {
        self.configuration = configuration
        if let session {
            self.session = session
#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
            self.testBridge = nil
            self.testBridgeTrustDelegate = nil
#endif
        } else {
            let sessionConfiguration = URLSessionConfiguration.default
            sessionConfiguration.timeoutIntervalForRequest = configuration.requestTimeout
            sessionConfiguration.timeoutIntervalForResource = configuration.resourceTimeout
#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
            if let bridge = UITestTLSBridgeConfiguration(
                environment: ProcessInfo.processInfo.environment,
                baseURL: configuration.baseURL
            ) {
                let delegate = UITestTLSBridgeTrustDelegate(bridge: bridge)
                self.testBridge = bridge
                self.testBridgeTrustDelegate = delegate
                self.session = URLSession(configuration: sessionConfiguration, delegate: delegate, delegateQueue: nil)
            } else {
                self.testBridge = nil
                self.testBridgeTrustDelegate = nil
                self.session = URLSession(configuration: sessionConfiguration)
            }
#else
            self.session = URLSession(configuration: sessionConfiguration)
#endif
        }
    }

    func send<Response: Decodable & Sendable>(
        _ request: APIRequest,
        as type: Response.Type
    ) async throws -> Response {
        let (data, response) = try await perform(request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPClientError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw makeHTTPError(statusCode: httpResponse.statusCode, data: data)
        }

        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw HTTPClientError.decoding
        }
    }

    func send(_ request: APIRequest) async throws {
        let (data, response) = try await perform(request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPClientError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw makeHTTPError(statusCode: httpResponse.statusCode, data: data)
        }
    }

    private func perform(_ request: APIRequest) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        let urlRequest = try makeURLRequest(request)

        do {
            return try await session.data(for: urlRequest)
        } catch is CancellationError {
            throw HTTPClientError.cancelled
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw HTTPClientError.cancelled
            case .timedOut:
                throw HTTPClientError.timedOut
            case .notConnectedToInternet, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed:
                throw HTTPClientError.networkUnavailable
            default:
                throw HTTPClientError.networkUnavailable
            }
        } catch {
            throw HTTPClientError.networkUnavailable
        }
    }

    private func makeURLRequest(_ request: APIRequest) throws -> URLRequest {
        guard let url = endpointURL(for: request.path, queryItems: request.queryItems) else {
            throw HTTPClientError.invalidURL
        }
#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
        if let testBridge, !testBridge.allows(url) {
            throw HTTPClientError.invalidURL
        }
#endif
        var urlRequest = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: configuration.requestTimeout
        )
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if request.body != nil {
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = request.bearerToken {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        for (name, value) in request.headers where name.caseInsensitiveCompare("Authorization") != .orderedSame {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
#if DEBUG && LUMINO_UI_TEST_TLS_TRUST
        if let testBridge {
            urlRequest.setValue(testBridge.secret, forHTTPHeaderField: "X-Lumino-Test-Bridge-Token")
        }
#endif
        return urlRequest
    }

    private func endpointURL(for path: String, queryItems: [URLQueryItem]) -> URL? {
        let normalizedPath = path.split(separator: "/").joined(separator: "/")
        let endpoint = configuration.baseURL.appending(path: normalizedPath)
        guard !queryItems.isEmpty else { return endpoint }
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = queryItems
        return components.url
    }

    private func makeHTTPError(statusCode: Int, data: Data) -> HTTPClientError {
        let errorResponse = try? JSONDecoder().decode(APIErrorResponse.self, from: data)
        return .http(statusCode: statusCode, error: errorResponse)
    }
}


nonisolated protocol PrivateBinaryHTTPClient: Sendable {
    func privateBytes(_ request: APIRequest, allowedTypes: Set<String>) async throws -> Data
}

nonisolated private final class RejectPrivateRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated enum PrivateBinaryResponsePolicy {
    static let maximumBytes = 5 * 1024 * 1024

    static func permits(_ response: HTTPURLResponse, types: Set<String>) -> Bool {
        guard (200..<300).contains(response.statusCode), let mime = response.mimeType?.lowercased(),
              types.contains(mime), response.expectedContentLength <= maximumBytes else { return false }
        return true
    }
}

extension URLSessionHTTPClient: PrivateBinaryHTTPClient {
    func privateBytes(_ request: APIRequest, allowedTypes: Set<String>) async throws -> Data {
        try Task.checkCancellation()
        var urlRequest = try makeURLRequest(request)
        urlRequest.cachePolicy = .reloadIgnoringLocalCacheData
        urlRequest.httpShouldHandleCookies = false
        urlRequest.setValue(allowedTypes.sorted().joined(separator: ", "), forHTTPHeaderField: "Accept")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = configuration.requestTimeout
        config.timeoutIntervalForResource = configuration.resourceTimeout
        let privateSession = URLSession(configuration: config, delegate: RejectPrivateRedirects(), delegateQueue: nil)
        defer { privateSession.invalidateAndCancel() }
        let (stream, response) = try await privateSession.bytes(for: urlRequest)
        guard let http = response as? HTTPURLResponse,
              PrivateBinaryResponsePolicy.permits(http, types: allowedTypes) else { throw HTTPClientError.invalidResponse }
        var bytes = Data()
        for try await byte in stream {
            try Task.checkCancellation()
            guard bytes.count < PrivateBinaryResponsePolicy.maximumBytes else {
                bytes.resetBytes(in: 0..<bytes.count)
                throw HTTPClientError.invalidResponse
            }
            bytes.append(byte)
        }
        guard !bytes.isEmpty else { throw HTTPClientError.invalidResponse }
        return bytes
    }
}
