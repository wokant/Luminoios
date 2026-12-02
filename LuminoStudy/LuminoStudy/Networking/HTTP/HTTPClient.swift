import Foundation

nonisolated enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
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

    init(configuration: APIConfiguration, session: URLSession? = nil) {
        self.configuration = configuration
        if let session {
            self.session = session
        } else {
            let sessionConfiguration = URLSessionConfiguration.default
            sessionConfiguration.timeoutIntervalForRequest = configuration.requestTimeout
            sessionConfiguration.timeoutIntervalForResource = configuration.resourceTimeout
            self.session = URLSession(configuration: sessionConfiguration)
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
