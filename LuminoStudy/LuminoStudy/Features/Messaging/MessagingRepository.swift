import Foundation

nonisolated enum MessagingRole: String, Sendable {
    case student, guardian, teacher
    var base: String { "\(rawValue)-portal/messages" }
    var conversations: String { self == .student ? base : "\(base)/conversations" }
}

nonisolated struct MessagePerson: Decodable, Identifiable, Sendable {
    let id: String
    let firstName: String
    let lastName: String
    var name: String { "\(firstName) \(lastName)" }
}
nonisolated struct ConversationSummary: Decodable, Identifiable, Sendable {
    let id: String
    let subject: String?
    let participants: [MessagePerson]
    let unread: Bool
}
nonisolated struct ConversationPage: Decodable, Sendable {
    let items: [ConversationSummary]
    let hasNext: Bool?
}
nonisolated struct ConversationMessage: Decodable, Identifiable, Sendable {
    let id: String
    let body: String
    let mine: Bool
    let createdAt: String
}
nonisolated struct ConversationDetail: Decodable, Sendable {
    let id: String
    let subject: String?
    let messages: [ConversationMessage]
}
nonisolated struct MessageReceipt: Decodable, Sendable { let id: String }
private nonisolated struct MessageBody: Encodable {
    let body: String
    let clientMessageId: String
}
private nonisolated struct ConversationBody: Encodable {
    let participantUserId: String
    let studentId: String?
    let subject: String?
}

nonisolated protocol MessagingRepository: Sendable {
    func list(role: MessagingRole, school: String, student: String?, page: Int, archived: Bool) async throws -> ConversationPage
    func detail(role: MessagingRole, school: String, id: String) async throws -> ConversationDetail
    func recipients(role: MessagingRole, school: String, student: String?) async throws -> [MessagePerson]
    func create(role: MessagingRole, school: String, student: String?, recipient: String, subject: String?) async throws -> ConversationDetail
    func send(role: MessagingRole, school: String, id: String, body: String, key: String) async throws
    func archive(school: String, id: String, archived: Bool) async throws
}

nonisolated struct RemoteMessagingRepository: MessagingRepository {
    let http: any HTTPClient
    let auth: any AuthenticationRepository

    private func request<T: Decodable & Sendable>(_ school: String, _ path: String,
        method: HTTPMethod = .get, body: Data? = nil, query: [URLQueryItem] = []) async throws -> T {
        guard !school.isEmpty else { throw HTTPClientError.invalidResponse }
        return try await http.send(APIRequest(path: path, method: method, body: body,
            bearerToken: try await auth.validAccessToken(), headers: ["X-School-Id": school], queryItems: query), as: T.self)
    }
    func list(role: MessagingRole, school: String, student: String?, page: Int, archived: Bool) async throws -> ConversationPage {
        var query: [URLQueryItem] = []
        if role != .student {
            query.append(.init(name: "page", value: String(page)))
            if role == .guardian, let student { query.append(.init(name: "studentId", value: student)) }
            if role == .teacher { query.append(.init(name: "archived", value: String(archived))) }
        }
        if role == .guardian && (student?.isEmpty ?? true) { throw HTTPClientError.invalidResponse }
        return try await request(school, role.conversations, query: query)
    }
    func detail(role: MessagingRole, school: String, id: String) async throws -> ConversationDetail {
        guard UUID(uuidString: id) != nil else { throw HTTPClientError.invalidResponse }
        return try await request(school, "\(role.conversations)/\(id)")
    }
    func recipients(role: MessagingRole, school: String, student: String?) async throws -> [MessagePerson] {
        guard role != .student, role != .guardian || !(student?.isEmpty ?? true) else { throw HTTPClientError.invalidResponse }
        return try await request(school, "\(role.base)/recipients",
            query: student.map { [.init(name: "studentId", value: $0)] } ?? [])
    }
    func create(role: MessagingRole, school: String, student: String?, recipient: String, subject: String?) async throws -> ConversationDetail {
        guard role != .student, UUID(uuidString: recipient) != nil,
              role != .guardian || !(student?.isEmpty ?? true) else { throw HTTPClientError.invalidResponse }
        return try await request(school, role.conversations, method: .post,
            body: JSONEncoder().encode(ConversationBody(participantUserId: recipient, studentId: student, subject: subject)))
    }
    func send(role: MessagingRole, school: String, id: String, body: String, key: String) async throws {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UUID(uuidString: id) != nil, !text.isEmpty, text.count <= 5000 else { throw HTTPClientError.invalidResponse }
        let _: MessageReceipt = try await request(school, "\(role.conversations)/\(id)/messages", method: .post,
            body: JSONEncoder().encode(MessageBody(body: text, clientMessageId: key)))
    }
    func archive(school: String, id: String, archived: Bool) async throws {
        guard UUID(uuidString: id) != nil else { throw HTTPClientError.invalidResponse }
        try await http.send(APIRequest(path: "teacher-portal/messages/conversations/\(id)/archive", method: .patch,
            bearerToken: try await auth.validAccessToken(), headers: ["X-School-Id": school],
            queryItems: [.init(name: "archived", value: String(archived))]))
    }
}
