import Foundation

extension Notification.Name {
    static let luminoOfflineConnectivityRestored = Notification.Name("com.wokant.LuminoStudy.offline-connectivity-restored")
    static let luminoOfflineConnectivityLost = Notification.Name("com.wokant.LuminoStudy.offline-connectivity-lost")
    static let luminoOfflineAuthorizationRequired = Notification.Name("com.wokant.LuminoStudy.offline-authorization-required")
    static let luminoOfflineSnapshotStatusChanged = Notification.Name("com.wokant.LuminoStudy.offline-snapshot-status-changed")
}

struct OfflineProcessLease: Equatable, Sendable {
    static let maximumDuration: TimeInterval = 8 * 60 * 60

    let id: UUID
    let bootSessionID: String?
    let expiresAtUptime: TimeInterval

    init(validatedAtUptime uptime: TimeInterval, bootSessionID: String?, validFor: TimeInterval) {
        id = UUID()
        self.bootSessionID = bootSessionID
        expiresAtUptime = uptime + min(Self.maximumDuration, max(0, validFor))
    }

    func isValid(using clock: any OfflineMonotonicClock) -> Bool {
        guard let bootSessionID,
              bootSessionID == clock.bootSessionID,
              clock.uptime < expiresAtUptime else { return false }
        return true
    }

    func remaining(using clock: any OfflineMonotonicClock) -> TimeInterval {
        guard isValid(using: clock) else { return 0 }
        return max(0, expiresAtUptime - clock.uptime)
    }

    func restricted(to validFor: TimeInterval, using clock: any OfflineMonotonicClock) -> OfflineProcessLease? {
        guard isValid(using: clock) else { return nil }
        return OfflineProcessLease(
            validatedAtUptime: clock.uptime,
            bootSessionID: clock.bootSessionID,
            validFor: min(remaining(using: clock), max(0, validFor))
        )
    }
}

@MainActor
enum OfflineBackendAuthorizationSequence {
    static func authorize(
        expectedGeneration: UInt64,
        currentGeneration: () -> UInt64,
        waitForInvalidation: () async -> Bool,
        storageGeneration: () async -> UInt64,
        allowStoreAccess: (UInt64) async -> Bool,
        activate: () -> Void
    ) async -> Bool {
        guard await waitForInvalidation() else { return false }
        guard expectedGeneration == currentGeneration() else { return false }

        let expectedStorageGeneration = await storageGeneration()
        guard expectedGeneration == currentGeneration() else { return false }

        guard await allowStoreAccess(expectedStorageGeneration) else { return false }
        guard expectedGeneration == currentGeneration() else { return false }

        activate()
        return true
    }
}

/// Coalesces concurrent invalidation requests while allowing a failed attempt to be retried.
/// A successful attempt remains available to waiters until a later authorization/grant resets it.
@MainActor
final class OfflineInvalidationTask {
    private(set) var task: Task<Bool, Never>?
    private var attemptID: UUID?
    private var retryableFailure = false

    var hasTask: Bool {
        if case nil = task { return false }
        return true
    }

    @discardableResult
    func startIfNeeded(operation: @escaping @MainActor () async -> Bool) -> Task<Bool, Never> {
        if let task { return task }

        let attemptID = UUID()
        self.attemptID = attemptID
        let task = Task { @MainActor [weak self] in
            let succeeded = await operation()
            if !succeeded, self?.attemptID == attemptID {
                self?.retryableFailure = true
            }
            return succeeded
        }
        self.task = task
        return task
    }

    func retainPermanentFailure() {
        attemptID = UUID()
        retryableFailure = false
        task = Task { false }
    }

    func retryAfterExplicitInvalidationRequest() {
        guard retryableFailure else { return }
        clear()
    }

    func clear() {
        attemptID = nil
        retryableFailure = false
        task = nil
    }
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
    private static var processLease: OfflineProcessLease?
    private static var leaseExpirationTask: Task<Void, Never>?
    private static var accessGeneration: UInt64 = 0
    private static let invalidation = OfflineInvalidationTask()
    private static var offlineContext: OfflineAuthorizedContext?
    private static var activePortalContext: PortalContext?
    private static var authorizedScopes: [OfflineSnapshotScope] = []
    private static var offlineSession = false
    private(set) static var offlineAuthorizationValidatedAt: Date?
    private(set) static var lastSnapshotReadAt: Date?
    private(set) static var lastSnapshotReadIsFresh: Bool?
    private(set) static var lastSnapshotReadWasOffline = false
#if DEBUG
    private static var uiTestBackgroundTransitions = 0
    private static var uiTestForegroundExpiryPending = false
#endif

    static var storageInitialized: Bool { store != nil }
    static var offlineAccessEnabled: Bool {
        store != nil && accessEnabled && processLease?.isValid(using: SystemOfflineMonotonicClock()) == true
    }
    static var isOfflineSession: Bool { offlineAccessEnabled && offlineSession }

    static func applicationStarted() async {
        // The process-local gate starts closed and is never hydrated from snapshots.
        await maintenance?.applicationStarted()
    }

    /// Closes expired offline authorization synchronously before foreground UI can render.
    static func validateOfflineAuthorizationBeforeForegroundMaintenance() {
        let hasActiveAuthorization = accessEnabled || offlineContext != nil
        guard shouldCloseExpiredForegroundLease(
            hasActiveAuthorization: hasActiveAuthorization,
            lease: processLease,
            using: SystemOfflineMonotonicClock()
        ) else { return }
        closeProcessLease(notify: true)
    }

    static func shouldCloseExpiredForegroundLease(
        hasActiveAuthorization: Bool,
        lease: OfflineProcessLease?,
        using clock: any OfflineMonotonicClock
    ) -> Bool {
        hasActiveAuthorization && lease?.isValid(using: clock) != true
    }

    static func returnedToForeground() async {
        validateOfflineAuthorizationBeforeForegroundMaintenance()
#if DEBUG
        await pauseForegroundMaintenanceForUITestIfRequested()
#endif
        let generation = accessGeneration
        await maintenance?.returnedToForeground()
        guard generation == accessGeneration else { return }
        guard let current = offlineContext else { return }
        guard let store else {
            closeProcessLease(notify: true)
            return
        }
        guard offlineAccessEnabled else {
            closeProcessLease(notify: true)
            return
        }
        guard !authorizedScopes.isEmpty,
              let hint = activePortalContext,
              portalContext(hint, matches: current) else {
            closeProcessLease(notify: true)
            return
        }
        let expectedLeaseID = processLease?.id
        do {
            let access = try await store.discoverOfflineAccess(matching: hint)
            guard foregroundAuthorizationIsCurrent(
                expectedGeneration: generation,
                currentGeneration: accessGeneration,
                expectedPortalContext: hint,
                currentPortalContext: activePortalContext,
                expectedOfflineContext: current,
                currentOfflineContext: offlineContext,
                expectedLeaseID: expectedLeaseID,
                currentLeaseID: processLease?.id
            ) else { return }
            guard offlineAccessEnabled else {
                closeProcessLease(notify: true)
                return
            }
            guard let access else {
                closeProcessLease(notify: true)
                return
            }
            guard sameAuthorizationContext(current, access.context) else {
                closeProcessLease(notify: true)
                return
            }
            let currentProcessScopes = access.scopes.filter { authorizedScopes.contains($0) }
            guard !currentProcessScopes.isEmpty else {
                closeProcessLease(notify: true)
                return
            }
            offlineContext = access.context
            authorizedScopes = currentProcessScopes
            activateProcessLease(validFor: access.authorizationValidFor, notifyWhenExpired: true)
        } catch {
            guard foregroundAuthorizationIsCurrent(
                expectedGeneration: generation,
                currentGeneration: accessGeneration,
                expectedPortalContext: hint,
                currentPortalContext: activePortalContext,
                expectedOfflineContext: current,
                currentOfflineContext: offlineContext,
                expectedLeaseID: expectedLeaseID,
                currentLeaseID: processLease?.id
            ) else { return }
            closeProcessLease(notify: true)
        }
    }

#if DEBUG
    /// Test-only simulation of an OS-suspended process whose lease expired before resume.
    static func expireOfflineProcessLeaseForUITestIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("--ui-test-expire-offline-lease-on-background") else { return }
        uiTestBackgroundTransitions += 1
        guard uiTestBackgroundTransitions == 2 else { return }
        let clock = SystemOfflineMonotonicClock()
        guard let bootSessionID = clock.bootSessionID else { return }
        guard accessEnabled || offlineContext != nil else { return }
        leaseExpirationTask?.cancel()
        leaseExpirationTask = nil
        processLease = OfflineProcessLease(
            validatedAtUptime: clock.uptime - 1,
            bootSessionID: bootSessionID,
            validFor: 0
        )
        uiTestForegroundExpiryPending = true
    }

    private static func pauseForegroundMaintenanceForUITestIfRequested() async {
        guard uiTestForegroundExpiryPending,
              ProcessInfo.processInfo.arguments.contains("--ui-test-delay-foreground-maintenance") else { return }
        uiTestForegroundExpiryPending = false
        try? await Task.sleep(for: .seconds(8))
    }
#endif

    static func connectivityRestored() async {
        await maintenance?.connectivityRestored()
    }

    static func connectivityLost() async {
        let generation = accessGeneration
        guard offlineAccessEnabled,
              let store,
              let hint = activePortalContext,
              let authorizedOfflineContext = offlineContext,
              !authorizedScopes.isEmpty else {
            requireOnlineRevalidationAfterConnectivityLoss(ifGeneration: generation)
            return
        }
        let access: OfflineAuthorizedSnapshotAccess
        do {
            guard let discovered = try await verifiedAccessForConnectivityLoss(
                matching: hint,
                existingContext: authorizedOfflineContext,
                authorizedScopes: authorizedScopes,
                using: store
            ) else {
                requireOnlineRevalidationAfterConnectivityLoss(ifGeneration: generation)
                return
            }
            access = discovered
        } catch {
            requireOnlineRevalidationAfterConnectivityLoss(ifGeneration: generation)
            return
        }
        guard generation == accessGeneration else { return }
        guard offlineAccessEnabled else {
            requireOnlineRevalidationAfterConnectivityLoss(ifGeneration: generation)
            return
        }
        guard let restrictedLease = processLease?.restricted(
            to: access.authorizationValidFor,
            using: SystemOfflineMonotonicClock()
        ), restrictedLease.isValid(using: SystemOfflineMonotonicClock()) else {
            requireOnlineRevalidationAfterConnectivityLoss(ifGeneration: generation)
            return
        }
        activateProcessLease(restrictedLease, notifyWhenExpired: true)
        offlineContext = access.context
        authorizedScopes = access.scopes
        if offlineAuthorizationValidatedAt == nil {
            offlineAuthorizationValidatedAt = access.context.backendValidatedAt
        }
        offlineSession = true
        NotificationCenter.default.post(name: .luminoOfflineConnectivityLost, object: nil)
    }

    private static func requireOnlineRevalidationAfterConnectivityLoss(ifGeneration generation: UInt64) {
        guard generation == accessGeneration else { return }
        closeProcessLease(notify: false)
        NotificationCenter.default.post(name: .luminoOfflineAuthorizationRequired, object: nil)
    }

    static func verifiedAccessForConnectivityLoss(
        matching hint: PortalContext,
        existingContext: OfflineAuthorizedContext?,
        authorizedScopes: [OfflineSnapshotScope],
        using store: EncryptedOfflineSnapshotStore
    ) async throws -> OfflineAuthorizedSnapshotAccess? {
        guard hint.role == .student,
              let existingContext,
              !authorizedScopes.isEmpty,
              let access = try await store.discoverOfflineAccess(matching: hint),
              access.context.userID == hint.profileID,
              access.context.institutionID == hint.schoolID,
              access.context.role == hint.role.rawValue,
              !access.scopes.isEmpty else { return nil }
        guard sameAuthorizationContext(existingContext, access.context) else { return nil }
        let currentProcessScopes = access.scopes.filter { authorizedScopes.contains($0) }
        guard !currentProcessScopes.isEmpty else { return nil }
        return OfflineAuthorizedSnapshotAccess(
            context: access.context,
            scopes: currentProcessScopes.sorted {
                if $0.module.rawValue != $1.module.rawValue { return $0.module.rawValue < $1.module.rawValue }
                return $0.canonicalData.lexicographicallyPrecedes($1.canonicalData)
            },
            authorizationValidFor: access.authorizationValidFor
        )
    }

    static func foregroundAuthorizationIsCurrent(
        expectedGeneration: UInt64,
        currentGeneration: UInt64,
        expectedPortalContext: PortalContext,
        currentPortalContext: PortalContext?,
        expectedOfflineContext: OfflineAuthorizedContext,
        currentOfflineContext: OfflineAuthorizedContext?,
        expectedLeaseID: UUID?,
        currentLeaseID: UUID?
    ) -> Bool {
        expectedGeneration == currentGeneration
            && currentPortalContext.map { portalContext($0, matches: expectedPortalContext) } == true
            && currentOfflineContext == expectedOfflineContext
            && expectedLeaseID != nil
            && currentLeaseID == expectedLeaseID
    }

    private static func sameAuthorizationContext(
        _ expected: OfflineAuthorizedContext,
        _ actual: OfflineAuthorizedContext
    ) -> Bool {
        expected.userID == actual.userID
            && expected.institutionID == actual.institutionID
            && expected.role == actual.role
            && expected.studentID == actual.studentID
            && expected.contextRevision == actual.contextRevision
            && expected.deviceThumbprint == actual.deviceThumbprint
    }

    private static func activateProcessLease(
        validFor: TimeInterval = OfflineProcessLease.maximumDuration,
        notifyWhenExpired: Bool = false
    ) {
        let clock = SystemOfflineMonotonicClock()
        let lease = OfflineProcessLease(
            validatedAtUptime: clock.uptime,
            bootSessionID: clock.bootSessionID,
            validFor: validFor
        )
        activateProcessLease(lease, notifyWhenExpired: notifyWhenExpired)
    }

    private static func activateProcessLease(
        _ lease: OfflineProcessLease,
        notifyWhenExpired: Bool
    ) {
        let clock = SystemOfflineMonotonicClock()
        processLease = lease
        leaseExpirationTask?.cancel()
        let delay = lease.remaining(using: clock)
        leaseExpirationTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, processLease?.id == lease.id else { return }
            closeProcessLease(notify: notifyWhenExpired)
        }
    }

    private static func closeProcessLease(notify: Bool) {
        let hadActiveAuthorization = accessEnabled || offlineContext != nil
        accessEnabled = false
        processLease = nil
        leaseExpirationTask?.cancel()
        leaseExpirationTask = nil
        offlineSession = false
        offlineContext = nil
        activePortalContext = nil
        authorizedScopes = []
        offlineAuthorizationValidatedAt = nil
        lastSnapshotReadAt = nil
        lastSnapshotReadIsFresh = nil
        lastSnapshotReadWasOffline = false
        accessGeneration &+= 1
        if notify && hadActiveAuthorization {
            NotificationCenter.default.post(name: .luminoOfflineAuthorizationRequired, object: nil)
        }
    }

    /// A rejected bearer closes offline access before token refresh begins. Persisting
    /// the revalidation marker prevents an in-process refresh failure from leaving old
    /// snapshots eligible for a later process; online requests remain independent.
    static func authenticationChallengeReceived() async {
        let scopes = authorizedScopes
        closeProcessLease(notify: true)
        guard let store else { return }
        for scope in scopes {
            try? await store.authorizationRejected(statusCode: 401, scope: scope)
        }
    }

    static func onlineResponseSucceeded(matching hint: PortalContext) {
        // Revalidation establishes the active portal before the next grant is saved.
        guard activePortalContext == hint else { return }
        offlineSession = false
        lastSnapshotReadWasOffline = false
        NotificationCenter.default.post(name: .luminoOfflineSnapshotStatusChanged, object: nil)
    }

    /// Closes the read/write gate synchronously before the router changes context, then
    /// starts key-first invalidation. It intentionally returns immediately for UI routing.
    static func blockAndInvalidateAll() {
        accessEnabled = false
        processLease = nil
        leaseExpirationTask?.cancel()
        leaseExpirationTask = nil
        offlineSession = false
        offlineContext = nil
        activePortalContext = nil
        authorizedScopes = []
        offlineAuthorizationValidatedAt = nil
        lastSnapshotReadAt = nil
        lastSnapshotReadIsFresh = nil
        lastSnapshotReadWasOffline = false
        accessGeneration &+= 1
        invalidation.retryAfterExplicitInvalidationRequest()
        guard !invalidation.hasTask else { return }
        guard let store else {
            invalidation.retainPermanentFailure()
            return
        }
        invalidation.startIfNeeded {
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
        return await invalidation.task?.value ?? false
    }

    /// May be called only after Backend session and context validation. It waits for any
    /// prior invalidation to finish; an unsuccessful purge permanently keeps this process
    /// fail-closed until a later explicit invalidation succeeds.
    @discardableResult
    static func authorizeAfterBackendValidation() async -> Bool {
        await authorizeAfterBackendValidation(matching: nil)
    }

    /// Establishes the online context for this process. A persisted grant alone cannot
    /// authorize a new process; a verified grant from the current online flow must add
    /// the process-local scope before local reads are permitted.
    @discardableResult
    static func authorizeAfterBackendValidation(matching hint: PortalContext) async -> Bool {
        await authorizeAfterBackendValidation(matching: Optional(hint))
    }

    private static func authorizeAfterBackendValidation(matching hint: PortalContext?) async -> Bool {
        guard let store else { return false }
        let authorizationGeneration = accessGeneration
        return await OfflineBackendAuthorizationSequence.authorize(
            expectedGeneration: authorizationGeneration,
            currentGeneration: { accessGeneration },
            waitForInvalidation: {
                guard let task = invalidation.task else { return true }
                return await task.value
            },
            storageGeneration: { await store.authorizationGeneration() },
            allowStoreAccess: { generation in
                await store.allowAccessAfterBackendValidation(expectedGeneration: generation)
            },
            activate: {
                accessGeneration &+= 1
                activateProcessLease()
                accessEnabled = true
                offlineSession = false
                offlineContext = nil
                activePortalContext = hint
                authorizedScopes = []
                offlineAuthorizationValidatedAt = nil
                invalidation.clear()
            }
        )
    }

    static func read(
        module: OfflineAcademicModule,
        filters: [String: String] = [:],
        matching hint: PortalContext
    ) async throws -> OfflineStoredSnapshot? {
        guard offlineAccessEnabled else {
#if DEBUG
            await UITestOfflinePersistenceDiagnostics.record(
                event: "snapshot_read_result",
                fields: ["scopeMatched": false, "authorized": false, "decryptionSucceeded": false]
            )
#endif
            closeProcessLease(notify: true)
            throw OfflinePersistenceError.offlineAccessBlocked
        }
        guard store != nil,
              let offlineContext,
              portalContext(hint, matches: offlineContext),
              !authorizedScopes.isEmpty else {
#if DEBUG
            await UITestOfflinePersistenceDiagnostics.record(
                event: "snapshot_read_result",
                fields: ["scopeMatched": false, "authorized": false, "decryptionSucceeded": false]
            )
#endif
            return nil
        }
        let matchingScopes = authorizedScopes.filter {
            $0.module == module && $0.filters == filters
                && $0.userID == hint.profileID
                && $0.institutionID == hint.schoolID
                && $0.role == hint.role.rawValue
        }
        guard matchingScopes.count == 1, let scope = matchingScopes.first else {
#if DEBUG
            await UITestOfflinePersistenceDiagnostics.record(
                event: "snapshot_read_result",
                fields: ["scopeMatched": false, "authorized": false, "decryptionSucceeded": false]
            )
#endif
            return nil
        }
        do {
            let snapshot = try await read(scope: scope)
#if DEBUG
            await UITestOfflinePersistenceDiagnostics.record(
                event: "snapshot_read_result",
                fields: ["scopeMatched": true, "authorized": true, "decryptionSucceeded": snapshot != nil]
            )
#endif
            if let snapshot {
                lastSnapshotReadAt = snapshot.downloadedAt
                lastSnapshotReadIsFresh = snapshot.isFresh(using: SystemOfflineMonotonicClock())
                lastSnapshotReadWasOffline = true
            }
            return snapshot
        } catch {
#if DEBUG
            await UITestOfflinePersistenceDiagnostics.record(
                event: "snapshot_read_result",
                fields: ["scopeMatched": true, "authorized": true, "decryptionSucceeded": false]
            )
#endif
            throw error
        }
    }

    /// Resolves a uniquely authorized year/period partition only from scopes loaded
    /// from verified grant receipts. A UI selection can narrow that set, never grant
    /// authority; ambiguous and incomplete grant scopes fail closed.
    static func uniquelyAuthorizedFilters(
        module: OfflineAcademicModule,
        requestedFilters: [String: String],
        matching hint: PortalContext
    ) async -> [String: String]? {
        guard offlineAccessEnabled,
              hint.role == .student,
              let offlineContext,
              portalContext(hint, matches: offlineContext),
              !authorizedScopes.isEmpty else { return nil }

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
            closeProcessLease(notify: true)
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
#if DEBUG
        let processLeaseEnabled = offlineAccessEnabled
        let contextMatches = (offlineContext == nil || offlineContext?.userID == hint.profileID)
            && (offlineContext == nil || offlineContext?.institutionID == hint.schoolID)
            && (offlineContext == nil || offlineContext?.role == hint.role.rawValue)
        let scopeExpected = grant.claims.sub == hint.profileID
            && grant.claims.schoolId == hint.schoolID
            && grant.claims.role == hint.role.rawValue
            && grant.claims.modules.contains(where: {
                $0.module == module.rawValue && $0.methods == ["GET"] && $0.filters == filters
            })
        func result(_ succeeded: Bool) async -> Bool {
            await UITestOfflinePersistenceDiagnostics.record(
                event: "snapshot_save_result",
                fields: [
                    "processLeaseEnabled": processLeaseEnabled,
                    "contextMatches": contextMatches,
                    "expectedScope": scopeExpected,
                    "saveSucceeded": succeeded,
                ]
            )
            return succeeded
        }
#endif
        guard offlineAccessEnabled,
              offlineContext == nil || offlineContext?.userID == hint.profileID,
              offlineContext == nil || offlineContext?.institutionID == hint.schoolID,
              offlineContext == nil || offlineContext?.role == hint.role.rawValue,
              grant.claims.sub == hint.profileID,
              grant.claims.schoolId == hint.schoolID,
              grant.claims.role == hint.role.rawValue,
              grant.claims.modules.contains(where: {
                  $0.module == module.rawValue && $0.methods == ["GET"] && $0.filters == filters
              }) else {
#if DEBUG
            return await result(false)
#else
            return false
#endif
        }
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
                  activePortalContext.map({ portalContext($0, matches: hint) }) == true,
                  offlineContext.map({ context($0, matches: scope) }) ?? true,
                  generation == accessGeneration else {
#if DEBUG
                return await result(false)
#else
                return false
#endif
            }
            let draft = try OfflineSnapshotDraft(scope: scope, allowlistedPayload: payload)
            let verifiedContext = OfflineAuthorizedContext(
                scope: scope,
                grantID: grant.claims.jti,
                backendValidatedAt: Date(timeIntervalSince1970: TimeInterval(grant.backendValidatedAt))
            )
            let expectedOfflineContext = offlineContext
            try await save(draft, grant: grant)
            let sameContext = generation == accessGeneration
                && currentGenerationFor(hint: hint)
                && activePortalContext.map({ portalContext($0, matches: hint) }) == true
                && offlineContext == expectedOfflineContext
                && (expectedOfflineContext.map({ context($0, matches: scope) }) ?? true)
            guard registerPersistedScope(
                scope,
                into: &authorizedScopes,
                persistenceSucceeded: true,
                sameContext: sameContext
            ) else {
#if DEBUG
                return await result(false)
#else
                return false
#endif
            }
            if offlineContext == nil {
                offlineContext = verifiedContext
                offlineAuthorizationValidatedAt = Date(timeIntervalSince1970: TimeInterval(grant.backendValidatedAt))
            }
#if DEBUG
            return await result(true)
#else
            return true
#endif
        } catch {
#if DEBUG
            return await result(false)
#else
            return false
#endif
        }
    }

    /// Add a scope only after its snapshot has been persisted and the same context
    /// remains active. The function is also used to keep this gate independently testable.
    static func registerPersistedScope(
        _ scope: OfflineSnapshotScope,
        into authorizedScopes: inout [OfflineSnapshotScope],
        persistenceSucceeded: Bool,
        sameContext: Bool
    ) -> Bool {
        guard persistenceSucceeded, sameContext else { return false }
        if !authorizedScopes.contains(scope) {
            authorizedScopes.append(scope)
        }
        return true
    }

    private static func portalContext(_ actual: PortalContext, matches expected: PortalContext) -> Bool {
        actual.profileID == expected.profileID
            && actual.schoolID == expected.schoolID
            && actual.role == expected.role
    }

    private static func portalContext(_ actual: PortalContext, matches expected: OfflineAuthorizedContext) -> Bool {
        actual.profileID == expected.userID
            && actual.schoolID == expected.institutionID
            && actual.role.rawValue == expected.role
    }

    private static func context(_ actual: OfflineAuthorizedContext, matches scope: OfflineSnapshotScope) -> Bool {
        actual.userID == scope.userID
            && actual.sessionID == scope.sessionID
            && actual.deviceThumbprint == scope.deviceThumbprint
            && actual.institutionID == scope.institutionID
            && actual.role == scope.role
            && actual.studentID == scope.studentID
            && actual.contextRevision == scope.contextRevision
    }

    private static func currentGenerationFor(hint: PortalContext) -> Bool {
        // The selected context is represented by the equality-only hint captured
        // by the caller; generation checks in save() close the gate across logout.
        offlineAccessEnabled && (offlineContext == nil || (
            offlineContext?.userID == hint.profileID
                && offlineContext?.institutionID == hint.schoolID
                && offlineContext?.role == hint.role.rawValue
        ))
    }

    static func save(_ draft: OfflineSnapshotDraft, grant: OfflineGrantReceipt) async throws {
        guard let store, offlineAccessEnabled else {
            closeProcessLease(notify: true)
            throw OfflinePersistenceError.offlineAccessBlocked
        }
        let generation = accessGeneration
        try await store.save(draft, grant: grant)
        try await requireCurrentAccess(generation)
    }

    static func read(scope: OfflineSnapshotScope) async throws -> OfflineStoredSnapshot? {
        guard let store, offlineAccessEnabled else {
            closeProcessLease(notify: true)
            throw OfflinePersistenceError.offlineAccessBlocked
        }
        let generation = accessGeneration
        do {
            let snapshot = try await store.read(scope: scope)
            try await requireCurrentAccess(generation)
            return snapshot
        } catch {
            closeProcessLease(notify: true)
            throw error
        }
    }

    static func replaceGrant(
        scope: OfflineSnapshotScope,
        compactJWS: String,
        keySet: OfflineGrantKeySet,
        backendIssuedAt: Date
    ) async throws {
        guard let store else { throw OfflinePersistenceError.unavailableProtection }
        if let task = invalidation.task, !(await task.value) {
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
            if let task = invalidation.task, !(await task.value) {
                throw OfflinePersistenceError.keyUnavailable
            }
            throw OfflinePersistenceError.contextMismatch
        }
        accessGeneration &+= 1
        invalidation.clear()
    }

    static func authorizationRejected(statusCode: Int, scope: OfflineSnapshotScope) async throws {
        guard let store else { throw OfflinePersistenceError.unavailableProtection }
        if statusCode == 401 {
            closeProcessLease(notify: true)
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
        guard offlineAccessEnabled, accessGeneration == generation else {
            if let task = invalidation.task, !(await task.value) {
                throw OfflinePersistenceError.keyUnavailable
            }
            throw OfflinePersistenceError.contextMismatch
        }
    }
}
