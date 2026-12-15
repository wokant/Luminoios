import Combine
import SwiftUI
import UIKit
import XCTest
@testable import LuminoStudy

/// Headless visual evidence for the same screen used by the SwiftUI previews.
@MainActor
final class GuardianNotificationsRenderTests: XCTestCase {
    func testRenderInboxInSpanishLightAndEnglishDark() async throws {
        for (language, scheme, scenario) in [("es", ColorScheme.light, "inbox"), ("en", ColorScheme.dark, "inbox"), ("es", ColorScheme.light, "preferences"), ("en", ColorScheme.dark, "offline")] {
            let model = GuardianNotificationsViewModel(repository: RenderNotificationsRepository(offline: scenario == "offline"))
            if scenario == "preferences" {
                model.loadPreferences(userID: "synthetic-guardian", schoolID: "synthetic-school")
                for await value in model.$preferences.values { if value != nil { break } }
            } else {
                model.load(userID: "synthetic-guardian", schoolID: "synthetic-school")
                for await state in model.$state.values {
                    if case .content = state { break }
                    if case .connectionRequired = state { break }
                }
            }
            let view = NavigationStack { GuardianNotificationsScreen(model: model, userID: "synthetic-guardian", schoolID: "synthetic-school", initiallyShowsPreferences: scenario == "preferences") }
            .environment(\.locale, Locale(identifier: language))
            .environment(\.colorScheme, scheme)
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let previous = scene.windows.first(where: \.isKeyWindow)
            let window = UIWindow(windowScene: scene)
            let host = UIHostingController(rootView: view)
            window.rootViewController = host
            window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
            window.makeKeyAndVisible()
            try await Task.sleep(for: .seconds(2))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
                window.layer.render(in: context.cgContext)
            }
            window.isHidden = true
            previous?.makeKeyAndVisible()
            let attachment = XCTAttachment(image: image)
            attachment.name = "guardian-\(scenario)-\(language)-\(scheme == .dark ? "dark" : "light")"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

private struct RenderNotificationsRepository: GuardianNotificationsRepository {
    var offline = false
    func notifications(schoolID: String, cursor: String?) async throws -> GuardianNotificationPage {
        if offline { throw HTTPClientError.networkUnavailable }
        return GuardianNotificationPage(items: [GuardianNotification(id: "example", category: "ACADEMIC", title: "Aviso de ejemplo", body: "Contenido sintético", createdAt: "2026-12-15", readAt: nil)], nextCursor: nil, hasNext: false)
    }
    func unreadCount(schoolID: String) async throws -> Int { 1 }
    func markRead(schoolID: String, id: String) async throws -> GuardianNotification { throw HTTPClientError.invalidResponse }
    func preferences(schoolID: String) async throws -> GuardianPreferences {
        GuardianPreferences(messagesEnabled: true, eventsEnabled: true, tasksEnabled: false, academicEnabled: true)
    }
    func updatePreferences(schoolID: String, preferences: GuardianPreferences) async throws -> GuardianPreferences { preferences }
}
