import Combine
import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct GuardianNotificationsTests {
    @Test func clearsAccountScopedData() async {
        let model = GuardianNotificationsViewModel(repository: SyntheticNotificationsRepository())
        model.load(userID: "guardian", schoolID: "school")
        for await state in model.$state.values {
            if case .content = state { break }
        }
        #expect(model.matches(userID: "guardian", schoolID: "school"))
        #expect(!model.matches(userID: "other", schoolID: "school"))
        #expect(!model.matches(userID: "guardian", schoolID: "other"))
        model.clear()
        #expect(model.state == .idle)
        #expect(model.preferences == nil)
    }
}

private struct SyntheticNotificationsRepository: GuardianNotificationsRepository {
    func notifications(schoolID: String, cursor: String?) async throws -> GuardianNotificationPage {
        GuardianNotificationPage(items: [], nextCursor: nil, hasNext: false)
    }
    func unreadCount(schoolID: String) async throws -> Int { 0 }
    func markRead(schoolID: String, id: String) async throws -> GuardianNotification { throw HTTPClientError.invalidResponse }
    func preferences(schoolID: String) async throws -> GuardianPreferences {
        GuardianPreferences(messagesEnabled: true, eventsEnabled: false, tasksEnabled: true, academicEnabled: false)
    }
    func updatePreferences(schoolID: String, preferences: GuardianPreferences) async throws -> GuardianPreferences { preferences }
}
