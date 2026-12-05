import Foundation

nonisolated struct APIErrorResponse: Decodable, Sendable {
    let statusCode: Int
    let message: JSONValue
    let path: String
    let timestamp: String
}

nonisolated enum JSONValue: Decodable, Sendable {
    case string(String)
    case number(Double)
    case boolean(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        if let keyedContainer = try? decoder.container(keyedBy: DynamicCodingKey.self) {
            var values: [String: JSONValue] = [:]
            for key in keyedContainer.allKeys {
                values[key.stringValue] = try keyedContainer.decode(JSONValue.self, forKey: key)
            }
            self = .object(values)
            return
        }

        if var unkeyedContainer = try? decoder.unkeyedContainer() {
            var values: [JSONValue] = []
            while !unkeyedContainer.isAtEnd {
                values.append(try unkeyedContainer.decode(JSONValue.self))
            }
            self = .array(values)
            return
        }

        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let boolean = try? value.decode(Bool.self) {
            self = .boolean(boolean)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unsupported API error message value")
        }
    }
}

private nonisolated struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}

nonisolated enum HTTPClientError: Error, Sendable {
    case invalidURL
    case encoding
    case invalidResponse
    case decoding
    case http(statusCode: Int, error: APIErrorResponse?)
    case networkUnavailable
    case timedOut
    case cancelled

    func authenticationError(refreshing: Bool = false) -> AuthenticationError {
        switch self {
        case .http(let statusCode, _):
            switch statusCode {
            case 400:
                .validation
            case 401:
                refreshing ? .sessionExpired : .unauthorized
            case 403:
                refreshing ? .server(statusCode: statusCode) : .unauthorized
            case 429:
                .rateLimited
            default:
                .server(statusCode: statusCode)
            }
        case .timedOut:
            .timedOut
        case .cancelled:
            .cancelled
        case .networkUnavailable:
            .networkUnavailable
        case .invalidURL, .encoding, .invalidResponse, .decoding:
            .malformedResponse
        }
    }
}
