import Foundation

nonisolated struct GuardianNotification: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let category: String
    let title: String
    let body: String
    let createdAt: String
    let readAt: String?
}
nonisolated struct GuardianNotificationPage: Decodable, Sendable {
    let items: [GuardianNotification]
    let nextCursor: String?
    let hasNext: Bool
}
nonisolated struct GuardianUnreadCount: Decodable, Sendable { let count: Int }
nonisolated struct GuardianPreferences: Codable, Equatable, Sendable {
    var messagesEnabled: Bool
    var eventsEnabled: Bool
    var tasksEnabled: Bool
    var academicEnabled: Bool
}
nonisolated protocol GuardianNotificationsRepository: Sendable {
    func notifications(schoolID: String, cursor: String?) async throws -> GuardianNotificationPage
    func unreadCount(schoolID: String) async throws -> Int
    func markRead(schoolID: String, id: String) async throws -> GuardianNotification
    func preferences(schoolID: String) async throws -> GuardianPreferences
    func updatePreferences(schoolID: String, preferences: GuardianPreferences) async throws -> GuardianPreferences
}

extension GuardianAcademicRemoteRepository: GuardianNotificationsRepository {
    func notifications(schoolID: String, cursor: String?) async throws -> GuardianNotificationPage {
        try await sendNotificationRequest(path: "notifications/guardian", schoolID: schoolID, query: cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [], as: GuardianNotificationPage.self)
    }
    func unreadCount(schoolID: String) async throws -> Int {
        let result = try await sendNotificationRequest(path: "notifications/guardian/unread-count", schoolID: schoolID, as: GuardianUnreadCount.self)
        return result.count
    }
    func markRead(schoolID: String, id: String) async throws -> GuardianNotification {
        try await sendNotificationRequest(path: "notifications/guardian/\(id)/read", schoolID: schoolID, method: .patch, as: GuardianNotification.self)
    }
    func preferences(schoolID: String) async throws -> GuardianPreferences {
        try await sendNotificationRequest(path: "guardian-portal/account/preferences", schoolID: schoolID, as: GuardianPreferences.self)
    }
    func updatePreferences(schoolID: String, preferences: GuardianPreferences) async throws -> GuardianPreferences {
        try await sendNotificationRequest(path: "guardian-portal/account/preferences", schoolID: schoolID, method: .patch,
            body: JSONEncoder().encode(preferences), as: GuardianPreferences.self)
    }
}
