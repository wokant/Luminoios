import Foundation

nonisolated enum APIEnvironment: String, Sendable {
    case development
    case staging
    case production
}

nonisolated struct APIConfiguration: Sendable {
    enum ConfigurationError: Error, Equatable {
        case missingBaseURL
        case invalidBaseURL
        case insecureNonLocalEndpoint
        case insecureEnvironment
    }

    let environment: APIEnvironment
    let baseURL: URL
    let requestTimeout: TimeInterval
    let resourceTimeout: TimeInterval

    init(
        environment: APIEnvironment,
        baseURL: URL,
        requestTimeout: TimeInterval = 20,
        resourceTimeout: TimeInterval = 45
    ) throws {
        guard ["http", "https"].contains(baseURL.scheme?.lowercased() ?? ""),
              baseURL.host != nil else {
            throw ConfigurationError.invalidBaseURL
        }

        if baseURL.scheme?.lowercased() == "http" {
            guard environment == .development else {
                throw ConfigurationError.insecureEnvironment
            }
            guard Self.isLocalHost(baseURL.host ?? "") else {
                throw ConfigurationError.insecureNonLocalEndpoint
            }
        }

        self.environment = environment
        self.baseURL = baseURL
        self.requestTimeout = requestTimeout
        self.resourceTimeout = resourceTimeout
    }

    static func load(
        bundle: Bundle = .main,
        environmentValues: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> APIConfiguration {
        let info = bundle.infoDictionary ?? [:]
        let environmentName = environmentValues["LUMINO_API_ENVIRONMENT"]
            ?? info["LUMINO_API_ENVIRONMENT"] as? String
            ?? defaultEnvironmentName

        guard let environment = APIEnvironment(rawValue: environmentName.lowercased()) else {
            throw ConfigurationError.invalidBaseURL
        }

        let configuredBaseURL = environmentValues["LUMINO_API_BASE_URL"]
            ?? info["LUMINO_API_BASE_URL"] as? String
        let baseURLString: String

        if let configuredBaseURL, !configuredBaseURL.isEmpty,
           !configuredBaseURL.contains("$(") {
            baseURLString = configuredBaseURL
        } else if environment == .development {
            baseURLString = "http://127.0.0.1:3212/api/v1"
        } else {
            throw ConfigurationError.missingBaseURL
        }

        guard let baseURL = URL(string: baseURLString) else {
            throw ConfigurationError.invalidBaseURL
        }
        return try APIConfiguration(environment: environment, baseURL: baseURL)
    }

    private static var defaultEnvironmentName: String {
        #if DEBUG
        "development"
        #else
        "production"
        #endif
    }

    private static func isLocalHost(_ host: String) -> Bool {
        let normalizedHost = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return normalizedHost == "localhost"
            || normalizedHost == "::1"
            || normalizedHost == "127.0.0.1"
            || normalizedHost.hasPrefix("127.")
    }
}
