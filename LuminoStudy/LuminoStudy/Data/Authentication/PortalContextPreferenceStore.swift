import Foundation

nonisolated protocol PortalContextPreferenceStore: Sendable {
    func load(profileID: String) -> PortalContext?
    /// Returns a context only when exactly one saved account/context hint exists.
    /// The caller may compare it to signed offline claims, never use it as authority.
    func uniqueSavedContextHint() -> PortalContext?
    func save(_ context: PortalContext)
    func clear(profileID: String)
}

nonisolated extension PortalContextPreferenceStore {
    func uniqueSavedContextHint() -> PortalContext? { nil }
}

// UserDefaults is thread-safe, but its Foundation declaration is not Sendable
// in this SDK. The store only performs atomic UserDefaults operations and does
// not expose or mutate shared reference state outside those APIs.
nonisolated final class UserDefaultsPortalContextPreferenceStore: PortalContextPreferenceStore, @unchecked Sendable {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(profileID: String) -> PortalContext? {
        guard let data = defaults.data(forKey: key(profileID: profileID)) else { return nil }
        return try? JSONDecoder().decode(PortalContext.self, from: data)
    }

    func uniqueSavedContextHint() -> PortalContext? {
        let prefix = "com.wokant.LuminoStudy.portal-context."
        let contexts = defaults.dictionaryRepresentation().compactMap { key, value -> PortalContext? in
            guard key.hasPrefix(prefix), let data = value as? Data else { return nil }
            return try? JSONDecoder().decode(PortalContext.self, from: data)
        }
        guard contexts.count == 1 else { return nil }
        return contexts[0]
    }

    func save(_ context: PortalContext) {
        guard let data = try? JSONEncoder().encode(context) else { return }
        defaults.set(data, forKey: key(profileID: context.profileID))
    }

    func clear(profileID: String) {
        defaults.removeObject(forKey: key(profileID: profileID))
    }

    private func key(profileID: String) -> String {
        "com.wokant.LuminoStudy.portal-context.\(profileID)"
    }
}
