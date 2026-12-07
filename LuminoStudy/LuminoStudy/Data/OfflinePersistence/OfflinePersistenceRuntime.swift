import Foundation

@MainActor
enum OfflinePersistenceRuntime {
    private static let store: EncryptedOfflineSnapshotStore? = try? OfflinePersistenceFactory.makeProductionStore()
    private static let maintenance: OfflinePersistenceMaintenance? = store.map {
        OfflinePersistenceMaintenance(store: $0)
    }

    private static var accessEnabled = false
    private static var accessGeneration: UInt64 = 0
    private static var invalidationTask: Task<Bool, Never>?

    static var storageInitialized: Bool { store != nil }
    static var offlineAccessEnabled: Bool { store != nil && accessEnabled }

    static func applicationStarted() async {
        await maintenance?.applicationStarted()
    }

    static func returnedToForeground() async {
        await maintenance?.returnedToForeground()
    }

    static func connectivityRestored() async {
        await maintenance?.connectivityRestored()
    }

    /// Closes the read/write gate synchronously before the router changes context, then
    /// starts key-first invalidation. It intentionally returns immediately for UI routing.
    static func blockAndInvalidateAll() {
        accessEnabled = false
        accessGeneration &+= 1
        guard invalidationTask == nil else { return }
        guard let store else {
            invalidationTask = Task { false }
            return
        }
        invalidationTask = Task {
            do {
                try await store.invalidateAll()
                return true
            } catch {
                return false
            }
        }
    }

    /// Returns the explicit invalidation outcome. On failure, the synchronous gate remains
    /// closed, so online logout can continue without exposing offline data.
    @discardableResult
    static func invalidateAll() async -> Bool {
        blockAndInvalidateAll()
        return await invalidationTask?.value ?? false
    }

    /// May be called only after Backend session and context validation. It waits for any
    /// prior invalidation to finish; an unsuccessful purge permanently keeps this process
    /// fail-closed until a later explicit invalidation succeeds.
    @discardableResult
    static func authorizeAfterBackendValidation() async -> Bool {
        guard let store else { return false }
        if let invalidationTask, !(await invalidationTask.value) { return false }
        await store.allowAccessAfterBackendValidation()
        accessGeneration &+= 1
        accessEnabled = true
        invalidationTask = nil
        return true
    }

    static func save(_ draft: OfflineSnapshotDraft, grant: OfflineGrantReceipt) async throws {
        guard let store, accessEnabled else { throw OfflinePersistenceError.offlineAccessBlocked }
        let generation = accessGeneration
        try await store.save(draft, grant: grant)
        try await requireCurrentAccess(generation)
    }

    static func read(scope: OfflineSnapshotScope) async throws -> OfflineStoredSnapshot? {
        guard let store, accessEnabled else { throw OfflinePersistenceError.offlineAccessBlocked }
        let generation = accessGeneration
        let snapshot = try await store.read(scope: scope)
        try await requireCurrentAccess(generation)
        return snapshot
    }

    static func replaceGrant(
        scope: OfflineSnapshotScope,
        compactJWS: String,
        keySet: OfflineGrantKeySet,
        backendIssuedAt: Date
    ) async throws {
        guard let store else { throw OfflinePersistenceError.unavailableProtection }
        if let invalidationTask, !(await invalidationTask.value) {
            throw OfflinePersistenceError.keyUnavailable
        }
        let generation = accessGeneration
        try await store.replaceGrant(
            scope: scope,
            compactJWS: compactJWS,
            keySet: keySet,
            backendIssuedAt: backendIssuedAt
        )
        guard generation == accessGeneration else {
            if let invalidationTask, !(await invalidationTask.value) {
                throw OfflinePersistenceError.keyUnavailable
            }
            throw OfflinePersistenceError.contextMismatch
        }
        accessGeneration &+= 1
        accessEnabled = true
        invalidationTask = nil
    }

    static func authorizationRejected(statusCode: Int, scope: OfflineSnapshotScope) async throws {
        guard let store else { throw OfflinePersistenceError.unavailableProtection }
        if statusCode == 401 {
            accessEnabled = false
            accessGeneration &+= 1
        }
        try await store.authorizationRejected(statusCode: statusCode, scope: scope)
    }

    static func invalidate(scope: OfflineSnapshotScope) async throws {
        guard let store else { throw OfflinePersistenceError.unavailableProtection }
        try await store.invalidate(scope: scope)
    }

    private static func requireCurrentAccess(_ generation: UInt64) async throws {
        guard accessEnabled, accessGeneration == generation else {
            if let invalidationTask, !(await invalidationTask.value) {
                throw OfflinePersistenceError.keyUnavailable
            }
            throw OfflinePersistenceError.contextMismatch
        }
    }
}
