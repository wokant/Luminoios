import SwiftUI
import Foundation

struct OfflineSnapshotStatusBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @State private var showsOfflineStatus = false
#if DEBUG
    @Environment(\.offlineSnapshotPreviewStatus) private var previewStatus
#endif

    var body: some View {
        Group {
            if showsOfflineStatus {
                VStack(alignment: .leading, spacing: 4) {
                    Label(localized("Consulta sin conexión", "Offline access"), systemImage: "checkmark.icloud")
                        .labelStyle(.titleAndIcon)
                    if let validatedAt = offlineAuthorizationValidatedAt {
                        HStack(spacing: 4) {
                            Text(localized("Acceso validado", "Access verified"))
                            Text(validatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                        }
                    }
                    if let isFresh = snapshotIsFresh {
                        Text(isFresh
                            ? localized("Información actualizada", "Information is up to date")
                            : localized("Información desactualizada", "Information may be out of date"))
                    }
                    if let updatedAt = snapshotUpdatedAt {
                        HStack(spacing: 4) {
                            Text(localized("Última actualización", "Last updated"))
                            Text(updatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                        }
                    }
#if DEBUG
                    if previewStatus == nil,
                       ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant") {
                        Button(localized("Reanudar conexión de prueba", "Resume test connection")) {
                            Task { @MainActor in
                                await OfflinePersistenceRuntime.connectivityRestored()
                                NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
                            }
                        }
                    }
#endif
                }
                .font(.caption)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(LuminoColors.surface(for: colorScheme))
                .accessibilityIdentifier("offlineSnapshotStatus")
            }
        }
        .onAppear(perform: refreshOfflineStatus)
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineConnectivityLost)) { _ in
            refreshOfflineStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineSnapshotStatusChanged)) { _ in
            refreshOfflineStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: .luminoOfflineAuthorizationRequired)) { _ in
            refreshOfflineStatus()
        }
    }

    private func refreshOfflineStatus() {
#if DEBUG
        if let previewStatus {
            showsOfflineStatus = previewStatus.isOffline
            return
        }
#endif
        showsOfflineStatus = OfflinePersistenceRuntime.isOfflineSession
            || OfflinePersistenceRuntime.lastSnapshotReadWasOffline
    }

    private var offlineAuthorizationValidatedAt: Date? {
#if DEBUG
        if let previewStatus { return previewStatus.authorizationValidatedAt }
#endif
        return OfflinePersistenceRuntime.offlineAuthorizationValidatedAt
    }

    private var snapshotIsFresh: Bool? {
#if DEBUG
        if let previewStatus { return previewStatus.isFresh }
#endif
        return OfflinePersistenceRuntime.lastSnapshotReadIsFresh
    }

    private var snapshotUpdatedAt: Date? {
#if DEBUG
        if let previewStatus { return previewStatus.updatedAt }
#endif
        return OfflinePersistenceRuntime.lastSnapshotReadAt
    }

    private func localized(_ spanish: String, _ english: String) -> String {
        locale.identifier.lowercased().hasPrefix("en") ? english : spanish
    }
}

#if DEBUG
struct OfflineSnapshotPreviewStatus: Sendable {
    let isOffline: Bool
    let authorizationValidatedAt: Date?
    let updatedAt: Date?
    let isFresh: Bool?
}

private struct OfflineSnapshotPreviewStatusKey: EnvironmentKey {
    static let defaultValue: OfflineSnapshotPreviewStatus? = nil
}

extension EnvironmentValues {
    var offlineSnapshotPreviewStatus: OfflineSnapshotPreviewStatus? {
        get { self[OfflineSnapshotPreviewStatusKey.self] }
        set { self[OfflineSnapshotPreviewStatusKey.self] = newValue }
    }
}
#endif

struct DashboardSnapshotStatusBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
#if DEBUG
    @Environment(\.offlineSnapshotPreviewStatus) private var previewStatus
#endif

    let updatedAt: Date?
    let isFresh: Bool?
    let isOffline: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(statusText)
                    .accessibilityIdentifier("dashboardOfflineSnapshotStatus")
            } icon: {
                Image(systemName: isOffline ? "icloud.slash" : "checkmark.icloud")
            }
            if let updatedAt {
                HStack(spacing: 4) {
                    Text(locale.identifier.lowercased().hasPrefix("en") ? "Last updated" : "Última actualización")
                    Text(updatedAt, format: Date.FormatStyle(date: .numeric, time: .shortened, locale: locale))
                }
            }
#if DEBUG
            if isOffline,
               previewStatus == nil,
               ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant") {
                Button(locale.identifier.lowercased().hasPrefix("en") ? "Resume test connection" : "Reanudar conexión de prueba") {
                    Task { @MainActor in
                        await OfflinePersistenceRuntime.connectivityRestored()
                        NotificationCenter.default.post(name: .luminoOfflineConnectivityRestored, object: nil)
                    }
                }
                .accessibilityIdentifier("dashboardOfflineTestReconnect")
            }
#endif
        }
        .font(.caption)
        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(LuminoColors.surface(for: colorScheme))
    }

    private var statusText: String {
        let isEnglish = locale.identifier.lowercased().hasPrefix("en")
        if isOffline {
            if isFresh == false { return isEnglish ? "Stored information · stale" : "Información almacenada · desactualizada" }
            return isEnglish ? "Stored information · offline" : "Información almacenada · sin conexión"
        }
        return isEnglish ? "Saved for offline use" : "Guardado para consulta sin conexión"
    }
}
