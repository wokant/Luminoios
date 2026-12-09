import Foundation

extension Notification.Name {
    static let luminoOfflineConnectivityRestored = Notification.Name("com.wokant.LuminoStudy.offline-connectivity-restored")
}

@MainActor
enum OfflinePersistenceRuntime {
    private static let store: EncryptedOfflineSnapshotStore? = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-offline-signed-grant") {
            let prefix = "com.wokant.LuminoStudy.uitest.offline-context."
            guard let suiteName = ProcessInfo.processInfo.environment["LUMINO_UI_TEST_CONTEXT_SUITE"],
                  suiteName.hasPrefix(prefix) else { return nil }
            let suffix = String(suiteName.dropFirst(prefix.count))
            guard let uuid = UUID(uuidString: suffix) else { return nil }
            let namespace = "uitest-\(uuid.uuidString.lowercased())"
            return try? OfflinePersistenceFactory.makeProductionStore(
                keyVault: KeychainOfflineKeyVault(bundleIdentifier: "com.wokant.LuminoStudy.\(namespace)"),
                storageNamespace: namespace
            )
        }
        #endif
        return try? OfflinePersistenceFactory.makeProductionStore()
    }()
    private static let maintenance: OfflinePersistenceMaintenance? = store.map {
        OfflinePersistenceMaintenance(store: $0)
    }

    private static var accessEnabled = false
    private static var accessGeneration: UInt64 = 0
    private static var invalidationTask: Task<Bool, Never>?
    private static var offlineContext: OfflineAuthorizedContext?
    private static var authorizedScopes: [OfflineSnapshotScope] = []
    private static var offlineSession = false
    private(set) static var offlineAuthorizationValidatedAt: Date?
    private(set) static var lastSnapshotReadAt: Date?
    private(set) static var lastSnapshotReadIsFresh: Bool?
    private(set) static var lastSnapshotReadWasOffline = false

    static var storageInitialized: Bool { store != nil }
    static var offlineAccessEnabled: Bool { store != nil && accessEnabled }
    static var isOfflineSession: Bool { offlineAccessEnabled && offlineSession }

    static func applicationStarted() async {
        await maintenance?.applicationStarted()
    }

    static func returnedToForeground() async {
        await maintenance?.returnedToForeground()
    }

    static func connectivityRestored() async {
        await maintenance?.connectivityRestored()
    }

    static func onlineResponseSucceeded(matching hint: PortalContext) {
        guard offlineContext?.userID == hint.profileID,
              offlineContext?.institutionID == hint.schoolID,
              offlineContext?.role == hint.role.rawValue else { return }
        offlineSession = false
        lastSnapshotReadWasOffline = false
    }

    /// Closes the read/write gate synchronously before the router changes context, then
    /// starts key-first invalidation. It intentionally returns immediately for UI routing.
    static func blockAndInvalidateAll() {
        accessEnabled = false
        offlineSession = false
        offlineContext = nil
        authorizedScopes = []
        offlineAuthorizationValidatedAt = nil
        lastSnapshotReadAt = nil
        lastSnapshotReadIsFresh = nil
        lastSnapshotReadWasOffline = false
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
        offlineSession = false
        offlineContext = nil
        authorizedScopes = []
        offlineAuthorizationValidatedAt = nil
        invalidationTask = nil
        return true
    }

    /// Establishes an online-authorized context and imports only snapshots whose
    /// device-bound grant independently verifies against that exact selection.
    @discardableResult
    static func authorizeAfterBackendValidation(matching hint: PortalContext) async -> Bool {
        guard await authorizeAfterBackendValidation(), let store else { return false }
        let generation = accessGeneration
        do {
            let access = try await store.discoverOfflineAccess(matching: hint)
            guard generation == accessGeneration else { return false }
            if let access {
                offlineContext = access.context
                authorizedScopes = access.scopes
                offlineAuthorizationValidatedAt = access.context.backendValidatedAt
            }
            return true
        } catch {
            // Online service use remains available. Local academic access does not.
            offlineContext = nil
            authorizedScopes = []
            offlineSession = false
            offlineAuthorizationValidatedAt = nil
            return true
        }
    }

    /// Reopens the local read gate only after one encrypted, signed grant matches the
    /// existing account/institution/role selection hint. The hint never supplies authority.
    static func restoreOfflineAccess(matching hint: PortalContext) async -> OfflineAuthorizedContext? {
        guard let store else { return nil }
        if let invalidationTask, !(await invalidationTask.value) { return nil }
        let generation = accessGeneration
        do {
            guard let access = try await store.discoverOfflineAccess(matching: hint) else { return nil }
            guard generation == accessGeneration else { return nil }
            offlineContext = access.context
            authorizedScopes = access.scopes
            offlineAuthorizationValidatedAt = access.context.backendValidatedAt
            offlineSession = true
            accessGeneration &+= 1
            accessEnabled = true
            invalidationTask = nil
            return access.context
        } catch {
            accessEnabled = false
            offlineSession = false
            offlineContext = nil
            authorizedScopes = []
            offlineAuthorizationValidatedAt = nil
            accessGeneration &+= 1
            return nil
        }
    }

    static func read(
        module: OfflineAcademicModule,
        filters: [String: String] = [:],
        matching hint: PortalContext
    ) async throws -> OfflineStoredSnapshot? {
        guard accessEnabled else { throw OfflinePersistenceError.offlineAccessBlocked }
        guard let store else { throw OfflinePersistenceError.unavailableProtection }
        if authorizedScopes.isEmpty {
            guard let access = try await store.discoverOfflineAccess(matching: hint) else { return nil }
            authorizedScopes = access.scopes
            offlineContext = access.context
        }
        let matchingScopes = authorizedScopes.filter {
            $0.module == module && $0.filters == filters
                && $0.userID == hint.profileID
                && $0.institutionID == hint.schoolID
                && $0.role == hint.role.rawValue
        }
        guard matchingScopes.count == 1, let scope = matchingScopes.first else { return nil }
        let snapshot = try await read(scope: scope)
        if let snapshot {
            lastSnapshotReadAt = snapshot.downloadedAt
            lastSnapshotReadIsFresh = snapshot.isFresh(using: SystemOfflineMonotonicClock())
            lastSnapshotReadWasOffline = offlineSession
        }
        return snapshot
    }

    /// Resolves a uniquely authorized year/period partition only from scopes loaded
    /// from verified grant receipts. A UI selection can narrow that set, never grant
    /// authority; ambiguous and incomplete grant scopes fail closed.
    static func uniquelyAuthorizedFilters(
        module: OfflineAcademicModule,
        requestedFilters: [String: String],
        matching hint: PortalContext
    ) async -> [String: String]? {
        guard accessEnabled,
              hint.role == .student,
              offlineContext == nil || (
                  offlineContext?.userID == hint.profileID
                      && offlineContext?.institutionID == hint.schoolID
                      && offlineContext?.role == hint.role.rawValue
              ),
              let store else { return nil }

        if authorizedScopes.isEmpty {
            guard let access = try? await store.discoverOfflineAccess(matching: hint),
                  access.context.userID == hint.profileID,
                  access.context.institutionID == hint.schoolID,
                  access.context.role == hint.role.rawValue else { return nil }
            offlineContext = access.context
            authorizedScopes = access.scopes
        }

        return OfflineGrantScopeSelection.uniqueFilters(
            from: authorizedScopes,
            module: module,
            requestedFilters: requestedFilters,
            matching: hint
        )
    }

    static func handleAuthorizationFailure(
        statusCode: Int,
        module: OfflineAcademicModule,
        filters: [String: String] = [:],
        matching hint: PortalContext
    ) async {
        guard statusCode == 401 || statusCode == 403 else { return }
        var scopes = authorizedScopes.filter {
            $0.userID == hint.profileID && $0.institutionID == hint.schoolID
                && $0.role == hint.role.rawValue
        }
        if statusCode == 401 {
            accessEnabled = false
            offlineSession = false
            offlineContext = nil
            authorizedScopes = []
            accessGeneration &+= 1
        }
        guard let store else { return }
        if scopes.isEmpty, let discovered = try? await store.discoverOfflineAccess(matching: hint) {
            scopes = discovered.scopes
        }
        if statusCode == 403 {
            scopes.removeAll { $0.module != module || $0.filters != filters }
            authorizedScopes.removeAll { $0.module == module && $0.filters == filters }
        }
        for scope in scopes {
            try? await store.authorizationRejected(statusCode: statusCode, scope: scope)
        }
    }

    /// Persists a narrowly allowlisted snapshot only with a previously verified grant
    /// supplied by an authorized online flow. No grant is issued or fetched here.
    @discardableResult
    static func saveAuthorizedSnapshot(
        module: OfflineAcademicModule,
        payload: Data,
        grant: OfflineGrantReceipt,
        filters: [String: String] = [:],
        matching hint: PortalContext
    ) async -> Bool {
        guard accessEnabled,
              offlineContext == nil || offlineContext?.userID == hint.profileID,
              offlineContext == nil || offlineContext?.institutionID == hint.schoolID,
              offlineContext == nil || offlineContext?.role == hint.role.rawValue,
              grant.claims.sub == hint.profileID,
              grant.claims.schoolId == hint.schoolID,
              grant.claims.role == hint.role.rawValue,
              grant.claims.modules.contains(where: {
                  $0.module == module.rawValue && $0.methods == ["GET"] && $0.filters == filters
              }) else { return false }
        let generation = accessGeneration
        do {
            let scope = try OfflineSnapshotScope(
                userID: grant.claims.sub,
                sessionID: grant.claims.sid,
                deviceThumbprint: grant.claims.cnf.jkt,
                institutionID: grant.claims.schoolId,
                role: grant.claims.role,
                studentID: grant.claims.studentId,
                contextRevision: grant.claims.contextRevision,
                module: module,
                filters: filters
            )
            guard scope.module == module,
                  scope.filters == filters,
                  currentGenerationFor(hint: hint),
                  generation == accessGeneration else { return false }
            let draft = try OfflineSnapshotDraft(scope: scope, allowlistedPayload: payload)
            try await save(draft, grant: grant)
            guard generation == accessGeneration else { return false }
            return true
        } catch {
            return false
        }
    }

    private static func currentGenerationFor(hint: PortalContext) -> Bool {
        // The selected context is represented by the equality-only hint captured
        // by the caller; generation checks in save() close the gate across logout.
        accessEnabled && (offlineContext == nil || (
            offlineContext?.userID == hint.profileID
                && offlineContext?.institutionID == hint.schoolID
                && offlineContext?.role == hint.role.rawValue
        ))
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
            offlineSession = false
            offlineContext = nil
            authorizedScopes = []
            accessGeneration &+= 1
        } else if statusCode == 403 {
            authorizedScopes.removeAll { $0 == scope }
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
