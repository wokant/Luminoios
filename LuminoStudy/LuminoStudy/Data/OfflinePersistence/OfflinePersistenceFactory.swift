import Foundation
import SwiftData

enum OfflinePersistenceFactory {
    static func makeProductionStore(
        fileManager: FileManager = .default,
        keyVault: any OfflineKeyVault = KeychainOfflineKeyVault(),
        storageNamespace: String? = nil
    ) throws -> EncryptedOfflineSnapshotStore {
        guard let supportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw OfflinePersistenceError.storageFailure
        }
        let directoryName: String
        if let storageNamespace {
            guard storageNamespace.range(of: "^[a-z0-9-]{1,64}$", options: .regularExpression) != nil else {
                throw OfflinePersistenceError.invalidContext
            }
            directoryName = "OfflineAcademicStore-\(storageNamespace)"
        } else {
            directoryName = "OfflineAcademicStore"
        }
        var directory = supportDirectory.appendingPathComponent(directoryName, isDirectory: true)
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            try fileManager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: directory.path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
        } catch {
            throw OfflinePersistenceError.storageFailure
        }

        let storeURL = directory.appendingPathComponent("EncryptedSnapshots.store", isDirectory: false)
        let schema = Schema([OfflineEncryptedSnapshotRecord.self])
        let configuration = ModelConfiguration(
            "EncryptedSnapshots",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return EncryptedOfflineSnapshotStore(container: container, keyVault: keyVault, storeURL: storeURL)
        } catch {
            throw OfflinePersistenceError.storageFailure
        }
    }

    static func makeInMemoryStore(
        keyVault: any OfflineKeyVault,
        clock: any OfflineMonotonicClock
    ) throws -> EncryptedOfflineSnapshotStore {
        let schema = Schema([OfflineEncryptedSnapshotRecord.self])
        let configuration = ModelConfiguration("OfflineSnapshotsTests", schema: schema, isStoredInMemoryOnly: true)
        do {
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return EncryptedOfflineSnapshotStore(container: container, keyVault: keyVault, clock: clock)
        } catch {
            throw OfflinePersistenceError.storageFailure
        }
    }
}

actor OfflinePersistenceMaintenance {
    private let store: any OfflineSnapshotStore

    init(store: any OfflineSnapshotStore) { self.store = store }

    func applicationStarted() async { _ = try? await store.purgeExpired() }
    func returnedToForeground() async { _ = try? await store.purgeExpired() }
    func connectivityRestored() async { _ = try? await store.purgeExpired() }
    func storageOperationCompleted() async { _ = try? await store.purgeExpired() }
    func authorizationInvalidated() async throws { try await store.invalidateAll() }
}
