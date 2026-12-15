import SwiftUI

struct GuardianNotificationsScreen: View {
    @ObservedObject var model: GuardianNotificationsViewModel
    let userID: String
    let schoolID: String
    @State private var showPreferences: Bool

    init(model: GuardianNotificationsViewModel, userID: String, schoolID: String, initiallyShowsPreferences: Bool = false) {
        self.model = model
        self.userID = userID
        self.schoolID = schoolID
        _showPreferences = State(initialValue: initiallyShowsPreferences)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showPreferences {
                    preferences
                } else {
                    inbox
                }
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(showPreferences ? "guardian_preferences_title" : "guardian_notifications_title")
        .toolbar {
            Button(showPreferences ? "guardian_notifications_title" : "guardian_preferences_title") {
                showPreferences.toggle()
            }
        }
        .task(id: "\(userID)|\(schoolID)|\(showPreferences)") {
            if showPreferences { model.loadPreferences(userID: userID, schoolID: schoolID) }
            else { model.load(userID: userID, schoolID: schoolID) }
        }
    }

    @ViewBuilder private var inbox: some View {
        if !model.matches(userID: userID, schoolID: schoolID) {
            ProgressView()
        } else {
            switch model.state {
            case .idle, .loading: ProgressView()
            case .connectionRequired:
                GuardianAcademicError(title: "guardian_connection_required_title", message: "guardian_connection_required_message") {
                    model.load(userID: userID, schoolID: schoolID)
                }
            case .error:
                GuardianAcademicError(title: "guardian_dashboard_error_title", message: "guardian_dashboard_error_message") {
                    model.load(userID: userID, schoolID: schoolID)
                }
            case let .content(items, count, next):
                Text("guardian_unread_count \(count)").font(.headline)
                if items.isEmpty { Text("guardian_content_empty") }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.headline)
                        Text(item.body)
                        if item.readAt == nil {
                            Button("guardian_mark_read") { model.markRead(item.id) }
                        }
                    }
                }
                if next != nil {
                    Button("guardian_next_page") { model.nextPage() }
                }
            }
        }
    }

    @ViewBuilder private var preferences: some View {
        if model.matches(userID: userID, schoolID: schoolID), let value = model.preferences {
            Text("guardian_preferences_global_note").foregroundStyle(.secondary)
            Group {
            Toggle("guardian_pref_messages", isOn: binding(value, \.messagesEnabled))
            Toggle("guardian_pref_events", isOn: binding(value, \.eventsEnabled))
            Toggle("guardian_pref_tasks", isOn: binding(value, \.tasksEnabled))
            Toggle("guardian_pref_academic", isOn: binding(value, \.academicEnabled))
            }
            .disabled(model.saving)
            if model.preferenceError { Text("guardian_progress_error_message").foregroundStyle(.red) }
        } else if model.preferenceError {
            Button("guardian_progress_error_message") { model.loadPreferences(userID: userID, schoolID: schoolID) }
        } else { ProgressView() }
    }

    private func binding(_ value: GuardianPreferences, _ key: WritableKeyPath<GuardianPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { model.preferences?[keyPath: key] ?? value[keyPath: key] }, set: { enabled in
            guard var updated = model.preferences else { return }
            updated[keyPath: key] = enabled
            model.savePreferences(updated)
        })
    }
}

#if DEBUG
private struct GuardianNotificationsPreviewRepository: GuardianNotificationsRepository {
    func notifications(schoolID: String, cursor: String?) async throws -> GuardianNotificationPage {
        GuardianNotificationPage(items: [GuardianNotification(id: "example", category: "ACADEMIC", title: "Aviso de ejemplo", body: "Contenido sintético", createdAt: "2026-12-15", readAt: nil)], nextCursor: nil, hasNext: false)
    }
    func unreadCount(schoolID: String) async throws -> Int { 1 }
    func markRead(schoolID: String, id: String) async throws -> GuardianNotification { throw HTTPClientError.invalidResponse }
    func preferences(schoolID: String) async throws -> GuardianPreferences {
        GuardianPreferences(messagesEnabled: true, eventsEnabled: true, tasksEnabled: false, academicEnabled: true)
    }
    func updatePreferences(schoolID: String, preferences: GuardianPreferences) async throws -> GuardianPreferences { preferences }
}
#Preview("Guardian notificaciones · ES") {
    NavigationStack { GuardianNotificationsScreen(model: GuardianNotificationsViewModel(repository: GuardianNotificationsPreviewRepository()), userID: "example", schoolID: "example") }
}
#Preview("Guardian notifications · EN · dark") {
    NavigationStack { GuardianNotificationsScreen(model: GuardianNotificationsViewModel(repository: GuardianNotificationsPreviewRepository()), userID: "example", schoolID: "example") }
        .environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}
#endif
