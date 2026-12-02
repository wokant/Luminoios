import Foundation

nonisolated protocol PortalContextPreferenceStore: Sendable {
    func load(profileID: String) -> PortalContext?
    func save(_ context: PortalContext)
    func clear(profileID: String)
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
