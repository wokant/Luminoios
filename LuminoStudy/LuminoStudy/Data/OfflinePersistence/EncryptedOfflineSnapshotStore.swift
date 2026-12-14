import CryptoKit
import Foundation
import SwiftData

@Model
final class OfflineEncryptedSnapshotRecord {
    @Attribute(.unique) var recordID: UUID
    var partitionTag: Data
    var formatVersion: Int
    var sealedPayload: Data

    init(recordID: UUID, partitionTag: Data, formatVersion: Int, sealedPayload: Data) {
        self.recordID = recordID
        self.partitionTag = partitionTag
        self.formatVersion = formatVersion
        self.sealedPayload = sealedPayload
    }
}

nonisolated protocol OfflineSnapshotStore: Sendable {
    func save(_ draft: OfflineSnapshotDraft, grant: OfflineGrantReceipt) async throws
    func read(scope: OfflineSnapshotScope) async throws -> OfflineStoredSnapshot?
    func discoverOfflineAccess(matching hint: PortalContext) async throws -> OfflineAuthorizedSnapshotAccess?
    func replaceGrant(
        scope: OfflineSnapshotScope,
        compactJWS: String,
        keySet: OfflineGrantKeySet,
        backendIssuedAt: Date
    ) async throws
    func invalidate(scope: OfflineSnapshotScope) async throws
    func authorizationRejected(statusCode: Int, scope: OfflineSnapshotScope) async throws
    func invalidateAll() async throws
    func purgeExpired() async throws -> Int
}

private nonisolated struct StoredOfflineEnvelope: Codable, Sendable {
    let schemaVersion: Int
    let scope: OfflineSnapshotScope
    let payload: Data
    let downloadedAt: Date
    let freshUntil: Date
    let retentionExpiresAt: Date
    let retentionAnchorServerTime: Date
    let retentionBootSessionID: String
    let retentionAnchorUptime: TimeInterval
    let freshnessBootSessionID: String
    let freshnessAnchorUptime: TimeInterval
    let freshnessRemainingAtAnchor: TimeInterval
    let authorizationRevalidationRequired: Bool
    let grant: OfflineGrantReceipt
}

/// Stable authorization identity shared by separate signed module grants. A `jti`
/// identifies one grant, not the user's active session/context; each envelope is
/// independently signature-checked before its scope can join this identity.
private nonisolated struct OfflineAuthorizationIdentity: Hashable {
    let userID: String
    let sessionID: String
    let deviceThumbprint: String
    let institutionID: String
    let role: String
    let studentID: String
    let contextRevision: String
    let authVersion: Int

    init(_ context: OfflineAuthorizedContext, authVersion: Int) {
        userID = context.userID
        sessionID = context.sessionID
        deviceThumbprint = context.deviceThumbprint
        institutionID = context.institutionID
        role = context.role
        studentID = context.studentID
        contextRevision = context.contextRevision
        self.authVersion = authVersion
    }
}

actor EncryptedOfflineSnapshotStore: OfflineSnapshotStore {
    private static let formatVersion = 1
    private static let retentionInterval: TimeInterval = 7 * 24 * 60 * 60

    private let container: ModelContainer
    private let keyVault: any OfflineKeyVault
    private let clock: any OfflineMonotonicClock
    private let verifier: OfflineGrantVerifier
    private let storeURL: URL?
    private var operationGeneration: UInt64 = 0
    private var accessBlocked = false

    init(
        container: ModelContainer,
        keyVault: any OfflineKeyVault,
        clock: any OfflineMonotonicClock = SystemOfflineMonotonicClock(),
        storeURL: URL? = nil
    ) {
        self.container = container
        self.keyVault = keyVault
        self.clock = clock
        verifier = OfflineGrantVerifier(clock: clock)
        self.storeURL = storeURL
    }

    func save(_ draft: OfflineSnapshotDraft, grant: OfflineGrantReceipt) async throws {
        let generation = operationGeneration
        try requireAccess(generation: generation)
        _ = try await purgeExpired()
        try requireAccess(generation: generation)
        // The Backend-signed grant is the only time anchor accepted for this generic
        // persistence engine. A caller-provided GET timestamp could be advanced and
        // improperly extend both freshness and the seven-day retention ceiling. Using
        // signed iat is conservative: it may shorten retention by the grant/data request
        // gap, but can never extend retention beyond seven days from authorization.
        let trustedSnapshotTime = Date(timeIntervalSince1970: TimeInterval(grant.claims.iat))
        guard trustedSnapshotTime.timeIntervalSince1970 > 0,
              trustedSnapshotTime < Date(timeIntervalSince1970: TimeInterval(grant.claims.exp)) else {
            throw OfflinePersistenceError.invalidGrant
        }
        let deviceKey = try await keyVault.devicePublicJWK()
        try requireAccess(generation: generation)
        guard OfflineGrantVerifier.thumbprint(for: deviceKey) == draft.scope.deviceThumbprint else {
            throw OfflinePersistenceError.contextMismatch
        }
        _ = try verifier.verifyForOfflineUse(grant, expectedScope: draft.scope)
        guard let bootSessionID = clock.bootSessionID else { throw OfflinePersistenceError.unavailableProtection }
        let partitionTag = try await keyVault.partitionTag(for: draft.scope)
        try requireAccess(generation: generation)
        let keys = try await keyVault.keys(for: partitionTag)
        do {
            try requireAccess(generation: generation)
        } catch {
            try await keyVault.invalidate(partitionTag: partitionTag)
            throw error
        }
        guard keys.dataEncryptionKey.count == 32, keys.partitionIndexKey.count == 32 else {
            throw OfflinePersistenceError.unavailableProtection
        }

        let nowUptime = clock.uptime
        let freshnessClockUncertainty = TimeInterval(max(0, grant.backendValidatedAt - grant.claims.iat)) + 120
        let freshnessElapsedBeforeSave = max(0, nowUptime - grant.receivedAtUptime) + freshnessClockUncertainty
        let freshnessRemaining = max(0, draft.scope.module.freshnessInterval - freshnessElapsedBeforeSave)
        let retentionExpiresAt = trustedSnapshotTime.addingTimeInterval(Self.retentionInterval)
        let envelope = StoredOfflineEnvelope(
            schemaVersion: Self.formatVersion,
            scope: draft.scope,
            payload: draft.allowlistedPayload,
            downloadedAt: trustedSnapshotTime,
            freshUntil: trustedSnapshotTime.addingTimeInterval(draft.scope.module.freshnessInterval),
            retentionExpiresAt: retentionExpiresAt,
            retentionAnchorServerTime: trustedSnapshotTime,
            retentionBootSessionID: bootSessionID,
            retentionAnchorUptime: nowUptime,
            freshnessBootSessionID: bootSessionID,
            freshnessAnchorUptime: nowUptime,
            freshnessRemainingAtAnchor: freshnessRemaining,
            authorizationRevalidationRequired: false,
            grant: grant
        )
        try saveEnvelope(envelope, partitionTag: partitionTag, keys: keys)
    }

    func read(scope: OfflineSnapshotScope) async throws -> OfflineStoredSnapshot? {
        let generation = operationGeneration
        try requireAccess(generation: generation)
        _ = try await purgeExpired()
        try requireAccess(generation: generation)
        let deviceKey = try await keyVault.devicePublicJWK()
        try requireAccess(generation: generation)
        guard OfflineGrantVerifier.thumbprint(for: deviceKey) == scope.deviceThumbprint else {
            throw OfflinePersistenceError.contextMismatch
        }
        guard let partitionTag = try await keyVault.existingPartitionTag(for: scope) else { return nil }
        try requireAccess(generation: generation)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let records = try fetchRecords(in: context, partitionTag: partitionTag)
        guard let record = records.first else { return nil }
        guard record.formatVersion == Self.formatVersion else {
            throw OfflinePersistenceError.unsupportedSchema
        }
        guard let keys = try await keyVault.existingKeys(for: partitionTag) else {
            try requireAccess(generation: generation)
            context.delete(record)
            try save(context)
            return nil
        }
        try requireAccess(generation: generation)

        do {
            let envelope = try openEnvelope(record, scope: scope, partitionTag: partitionTag, keys: keys)
            try requireAccess(generation: generation)
            try validateRetention(envelope)
            guard !envelope.authorizationRevalidationRequired else {
                throw OfflinePersistenceError.authorizationRevalidationRequired
            }
            _ = try verifier.verifyForOfflineUse(envelope.grant, expectedScope: scope)
            return OfflineStoredSnapshot(
                payload: envelope.payload,
                downloadedAt: envelope.downloadedAt,
                freshUntil: envelope.freshUntil,
                retentionExpiresAt: envelope.retentionExpiresAt,
                freshnessBootSessionID: envelope.freshnessBootSessionID,
                freshnessAnchorUptime: envelope.freshnessAnchorUptime,
                freshnessRemainingAtAnchor: envelope.freshnessRemainingAtAnchor
            )
        } catch OfflinePersistenceError.expiredSnapshot {
            try await keyVault.invalidate(partitionTag: partitionTag)
            context.delete(record)
            try save(context)
            throw OfflinePersistenceError.expiredSnapshot
        } catch OfflinePersistenceError.expiredGrant {
            throw OfflinePersistenceError.expiredGrant
        } catch OfflinePersistenceError.authorizationRevalidationRequired {
            throw OfflinePersistenceError.authorizationRevalidationRequired
        } catch OfflinePersistenceError.offlineAccessBlocked {
            throw OfflinePersistenceError.offlineAccessBlocked
        } catch OfflinePersistenceError.unavailableProtection {
            throw OfflinePersistenceError.unavailableProtection
        } catch {
            try await keyVault.invalidate(partitionTag: partitionTag)
            context.delete(record)
            try save(context)
            throw OfflinePersistenceError.cryptographicFailure
        }
    }

    /// Scans only authenticated encrypted envelopes. The persisted selection is an equality
    /// hint; every returned identity is reconstructed from claims whose signature and
    /// device/session/monotonic constraints have just been revalidated.
    func discoverOfflineAccess(matching hint: PortalContext) async throws -> OfflineAuthorizedSnapshotAccess? {
        let generation = operationGeneration
        try requireAccess(generation: generation)
        _ = try await purgeExpired()
        try requireAccess(generation: generation)
        let deviceJWK = try await keyVault.devicePublicJWK()
        let deviceThumbprint = OfflineGrantVerifier.thumbprint(for: deviceJWK)
        guard !deviceThumbprint.isEmpty else { throw OfflinePersistenceError.unavailableProtection }
        try requireAccess(generation: generation)

        let context = ModelContext(container)
        context.autosaveEnabled = false
        let records = try context.fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>())
        var matching: [OfflineAuthorizationIdentity: Set<OfflineSnapshotScope>] = [:]
        var contextByIdentity: [OfflineAuthorizationIdentity: OfflineAuthorizedContext] = [:]
        var validityByContext: [OfflineAuthorizationIdentity: TimeInterval] = [:]

        for record in records {
            try requireAccess(generation: generation)
            guard record.formatVersion == Self.formatVersion,
                  let keys = try await keyVault.existingKeys(for: record.partitionTag) else {
                throw OfflinePersistenceError.keyUnavailable
            }
            try requireAccess(generation: generation)
            let envelope = try openEnvelope(record, scope: nil, partitionTag: record.partitionTag, keys: keys)
            try validateRetention(envelope)
            guard !envelope.authorizationRevalidationRequired else {
                throw OfflinePersistenceError.authorizationRevalidationRequired
            }
            let authorizationValidFor = try verifier.verifyForOfflineUse(
                envelope.grant,
                expectedScope: envelope.scope
            )

            let claims = envelope.grant.claims
            guard envelope.scope.deviceThumbprint == deviceThumbprint else {
                throw OfflinePersistenceError.contextMismatch
            }
            // A saved account/institution/role can select a grant but cannot authorize it.
            guard claims.sub == hint.profileID,
                  claims.schoolId == hint.schoolID,
                  claims.role == hint.role.rawValue else { continue }

            let verifiedContext = OfflineAuthorizedContext(
                scope: envelope.scope,
                grantID: claims.jti,
                backendValidatedAt: Date(timeIntervalSince1970: TimeInterval(claims.iat))
            )
            let identity = OfflineAuthorizationIdentity(verifiedContext, authVersion: claims.authVersion)
            matching[identity, default: []].insert(envelope.scope)
            if let existing = contextByIdentity[identity] {
                if verifiedContext.backendValidatedAt < existing.backendValidatedAt {
                    contextByIdentity[identity] = verifiedContext
                }
            } else {
                contextByIdentity[identity] = verifiedContext
            }
            validityByContext[identity] = min(
                validityByContext[identity] ?? authorizationValidFor,
                authorizationValidFor
            )
        }

        guard matching.count == 1,
              let (identity, scopes) = matching.first,
              let verifiedContext = contextByIdentity[identity] else {
            if matching.count > 1 { throw OfflinePersistenceError.contextMismatch }
            return nil
        }
        return OfflineAuthorizedSnapshotAccess(
            context: verifiedContext,
            scopes: scopes.sorted {
                if $0.module.rawValue != $1.module.rawValue { return $0.module.rawValue < $1.module.rawValue }
                return $0.canonicalData.lexicographicallyPrecedes($1.canonicalData)
            },
            authorizationValidFor: validityByContext[identity] ?? 0
        )
    }

    /// Replaces only a Backend-issued grant after the caller has revalidated session and context.
    /// The original download and retention timestamps are preserved; this cannot rescue a stale snapshot.
    func replaceGrant(
        scope: OfflineSnapshotScope,
        compactJWS: String,
        keySet: OfflineGrantKeySet,
        backendIssuedAt: Date
    ) async throws {
        let generation = operationGeneration
        try requireAccess(generation: generation)
        _ = try await purgeExpired()
        try requireAccess(generation: generation)
        let deviceKey = try await keyVault.devicePublicJWK()
        try requireAccess(generation: generation)
        guard OfflineGrantVerifier.thumbprint(for: deviceKey) == scope.deviceThumbprint else {
            throw OfflinePersistenceError.contextMismatch
        }
        let newGrant = try OfflineGrantVerifier(clock: clock).verifyOnline(
            compactJWS,
            keySet: keySet,
            expectedScope: scope,
            backendIssuedAt: backendIssuedAt
        )
        guard backendIssuedAt.timeIntervalSince1970 > 0,
              let currentBootSessionID = clock.bootSessionID,
              let partitionTag = try await keyVault.existingPartitionTag(for: scope),
              let keys = try await keyVault.existingKeys(for: partitionTag) else {
            throw OfflinePersistenceError.keyUnavailable
        }
        try requireAccess(generation: generation)

        let context = ModelContext(container)
        context.autosaveEnabled = false
        guard let record = try fetchRecords(in: context, partitionTag: partitionTag).first else {
            throw OfflinePersistenceError.keyUnavailable
        }
        let oldEnvelope = try openEnvelope(record, scope: scope, partitionTag: partitionTag, keys: keys)
        // A grant replacement can refresh authorization, never snapshot retention.
        // A boot change also breaks the monotonic retention anchor; revalidation alone
        // cannot safely reconstruct elapsed offline time, so a new online snapshot is required.
        guard oldEnvelope.retentionBootSessionID == currentBootSessionID else {
            throw OfflinePersistenceError.unavailableProtection
        }
        try validateRetention(oldEnvelope)
        guard backendIssuedAt < oldEnvelope.retentionExpiresAt else {
            try await keyVault.invalidate(partitionTag: partitionTag)
            context.delete(record)
            try save(context)
            throw OfflinePersistenceError.expiredSnapshot
        }
        let updated = StoredOfflineEnvelope(
            schemaVersion: oldEnvelope.schemaVersion,
            scope: oldEnvelope.scope,
            payload: oldEnvelope.payload,
            downloadedAt: oldEnvelope.downloadedAt,
            freshUntil: oldEnvelope.freshUntil,
            retentionExpiresAt: oldEnvelope.retentionExpiresAt,
            retentionAnchorServerTime: oldEnvelope.retentionAnchorServerTime,
            retentionBootSessionID: oldEnvelope.retentionBootSessionID,
            retentionAnchorUptime: oldEnvelope.retentionAnchorUptime,
            freshnessBootSessionID: oldEnvelope.freshnessBootSessionID,
            freshnessAnchorUptime: oldEnvelope.freshnessAnchorUptime,
            freshnessRemainingAtAnchor: oldEnvelope.freshnessRemainingAtAnchor,
            authorizationRevalidationRequired: false,
            grant: newGrant
        )
        try write(updated, to: record, partitionTag: partitionTag, keys: keys)
        try save(context)
        try applyFilesystemProtection()
    }

    func invalidate(scope: OfflineSnapshotScope) async throws {
        operationGeneration &+= 1
        let generation = operationGeneration
        guard let partitionTag = try await keyVault.existingPartitionTag(for: scope) else { return }
        guard operationGeneration == generation else { throw OfflinePersistenceError.contextMismatch }
        try await keyVault.invalidate(partitionTag: partitionTag)
        guard operationGeneration == generation else { throw OfflinePersistenceError.contextMismatch }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for record in try fetchRecords(in: context, partitionTag: partitionTag) { context.delete(record) }
        try save(context)
        try applyFilesystemProtection()
    }

    /// A 401 persists a revalidation gate before refresh starts; a failed or interrupted
    /// refresh therefore cannot expose the old snapshot after process restart. A 403
    /// destroys the affected partition key before best-effort row deletion.
    func authorizationRejected(statusCode: Int, scope: OfflineSnapshotScope) async throws {
        switch statusCode {
        case 401:
            guard let partitionTag = try await keyVault.existingPartitionTag(for: scope),
                  let keys = try await keyVault.existingKeys(for: partitionTag) else { return }
            let context = ModelContext(container)
            context.autosaveEnabled = false
            guard let record = try fetchRecords(in: context, partitionTag: partitionTag).first else { return }
            let envelope = try openEnvelope(record, scope: scope, partitionTag: partitionTag, keys: keys)
            let blocked = StoredOfflineEnvelope(
                schemaVersion: envelope.schemaVersion,
                scope: envelope.scope,
                payload: envelope.payload,
                downloadedAt: envelope.downloadedAt,
                freshUntil: envelope.freshUntil,
                retentionExpiresAt: envelope.retentionExpiresAt,
                retentionAnchorServerTime: envelope.retentionAnchorServerTime,
                retentionBootSessionID: envelope.retentionBootSessionID,
                retentionAnchorUptime: envelope.retentionAnchorUptime,
                freshnessBootSessionID: envelope.freshnessBootSessionID,
                freshnessAnchorUptime: envelope.freshnessAnchorUptime,
                freshnessRemainingAtAnchor: envelope.freshnessRemainingAtAnchor,
                authorizationRevalidationRequired: true,
                grant: envelope.grant
            )
            try write(blocked, to: record, partitionTag: partitionTag, keys: keys)
            try save(context)
            try applyFilesystemProtection()
        case 403:
            try await invalidate(scope: scope)
        default:
            break
        }
    }

    func invalidateAll() async throws {
        operationGeneration &+= 1
        accessBlocked = true
        defer {
            // Invalidate tokens captured while key invalidation is suspended, and make
            // sure a reentrant allow operation cannot leave the store open afterward.
            operationGeneration &+= 1
            accessBlocked = true
        }
        try await keyVault.invalidateAll()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for record in try context.fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>()) { context.delete(record) }
        try save(context)
        try applyFilesystemProtection()
    }

    /// Re-enables persistence only after the caller has revalidated the session and context
    /// with Backend. This does not replace a grant or bypass its authorization checks.
    func authorizationGeneration() -> UInt64 {
        operationGeneration
    }

    @discardableResult
    func allowAccessAfterBackendValidation(expectedGeneration: UInt64) -> Bool {
        guard operationGeneration == expectedGeneration else { return false }
        operationGeneration &+= 1
        accessBlocked = false
        return true
    }

    func purgeExpired() async throws -> Int {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let records = try context.fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>())
        var removed = 0
        for record in records {
            guard let keys = try await keyVault.existingKeys(for: record.partitionTag) else {
                context.delete(record)
                removed += 1
                continue
            }
            do {
                let envelope = try openEnvelope(record, scope: nil, partitionTag: record.partitionTag, keys: keys)
                do {
                    try validateRetention(envelope)
                } catch OfflinePersistenceError.expiredSnapshot {
                    try await keyVault.invalidate(partitionTag: record.partitionTag)
                    context.delete(record)
                    removed += 1
                }
            } catch OfflinePersistenceError.unavailableProtection {
                // A different boot session has no trusted monotonic continuity. Keep ciphertext,
                // deny use, and retry after a Backend time anchor is established.
                continue
            } catch {
                try await keyVault.invalidate(partitionTag: record.partitionTag)
                context.delete(record)
                removed += 1
            }
        }
        try save(context)
        try applyFilesystemProtection()
        return removed
    }

    private func saveEnvelope(
        _ envelope: StoredOfflineEnvelope,
        partitionTag: Data,
        keys: OfflineKeyMaterial
    ) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let existing = try fetchRecords(in: context, partitionTag: partitionTag).first
        let record = existing ?? OfflineEncryptedSnapshotRecord(
            recordID: UUID(),
            partitionTag: partitionTag,
            formatVersion: Self.formatVersion,
            sealedPayload: Data()
        )
        if existing == nil { context.insert(record) }
        try write(envelope, to: record, partitionTag: partitionTag, keys: keys)
        try save(context)
        try applyFilesystemProtection()
    }

    private func write(
        _ envelope: StoredOfflineEnvelope,
        to record: OfflineEncryptedSnapshotRecord,
        partitionTag: Data,
        keys: OfflineKeyMaterial
    ) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let plaintext = try encoder.encode(envelope)
        let box = try AES.GCM.seal(
            plaintext,
            using: SymmetricKey(data: keys.dataEncryptionKey),
            authenticating: Self.authenticatedData(recordID: record.recordID, partitionTag: partitionTag)
        )
        guard let combined = box.combined else { throw OfflinePersistenceError.cryptographicFailure }
        record.partitionTag = partitionTag
        record.formatVersion = Self.formatVersion
        record.sealedPayload = combined
    }

    private func openEnvelope(
        _ record: OfflineEncryptedSnapshotRecord,
        scope expectedScope: OfflineSnapshotScope?,
        partitionTag: Data,
        keys: OfflineKeyMaterial
    ) throws -> StoredOfflineEnvelope {
        guard record.partitionTag == partitionTag,
              record.formatVersion == Self.formatVersion,
              keys.dataEncryptionKey.count == 32,
              keys.partitionIndexKey.count == 32,
              let box = try? AES.GCM.SealedBox(combined: record.sealedPayload) else {
            throw OfflinePersistenceError.cryptographicFailure
        }
        let plaintext = try AES.GCM.open(
            box,
            using: SymmetricKey(data: keys.dataEncryptionKey),
            authenticating: Self.authenticatedData(recordID: record.recordID, partitionTag: partitionTag)
        )
        let envelope = try PropertyListDecoder().decode(StoredOfflineEnvelope.self, from: plaintext)
        guard envelope.schemaVersion == Self.formatVersion,
              expectedScope == nil || envelope.scope == expectedScope else {
            throw OfflinePersistenceError.contextMismatch
        }
        return envelope
    }

    private func validateRetention(_ envelope: StoredOfflineEnvelope) throws {
        guard let bootSessionID = clock.bootSessionID,
              bootSessionID == envelope.retentionBootSessionID,
              clock.uptime >= envelope.retentionAnchorUptime else {
            throw OfflinePersistenceError.unavailableProtection
        }
        let elapsed = clock.uptime - envelope.retentionAnchorUptime
        let remainingAtAnchor = envelope.retentionExpiresAt.timeIntervalSince(envelope.retentionAnchorServerTime)
        guard remainingAtAnchor > 0, elapsed < remainingAtAnchor else {
            throw OfflinePersistenceError.expiredSnapshot
        }
        // The absolute signed-server timestamp is rechecked against the current grant's iat
        // by verifyForOfflineUse below; no device wall clock can extend this retention window.
        guard envelope.grant.claims.iat < Int64(envelope.retentionExpiresAt.timeIntervalSince1970) else {
            throw OfflinePersistenceError.expiredSnapshot
        }
    }

    private func requireAccess(generation: UInt64) throws {
        guard !accessBlocked, operationGeneration == generation else {
            throw OfflinePersistenceError.offlineAccessBlocked
        }
    }

    private func fetchRecords(in context: ModelContext, partitionTag: Data) throws -> [OfflineEncryptedSnapshotRecord] {
        try context.fetch(FetchDescriptor<OfflineEncryptedSnapshotRecord>()).filter { $0.partitionTag == partitionTag }
    }

    private func save(_ context: ModelContext) throws {
        do { try context.save() } catch { throw OfflinePersistenceError.storageFailure }
    }

    func applyFilesystemProtection() throws {
        guard let storeURL else { return }
        let fileManager = FileManager.default
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        var directoryURL = storeURL.deletingLastPathComponent()
        do {
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: directoryURL.path
            )
            try directoryURL.setResourceValues(directoryValues)
        }
        catch { throw OfflinePersistenceError.storageFailure }
        let parent = storeURL.deletingLastPathComponent()
        let names = [storeURL.lastPathComponent, storeURL.lastPathComponent + "-wal", storeURL.lastPathComponent + "-shm", storeURL.lastPathComponent + "-journal"]
        for name in names {
            var item = parent.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: item.path) else { continue }
            do {
                try fileManager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: item.path)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try item.setResourceValues(values)
            } catch {
                throw OfflinePersistenceError.storageFailure
            }
        }
    }

    private static func authenticatedData(recordID: UUID, partitionTag: Data) -> Data {
        var data = Data("lumino-offline-snapshot-aad-v1".utf8)
        data.append(Data("crypto-schema-1".utf8))
        data.append(Data(recordID.uuidString.lowercased().utf8))
        data.append(partitionTag)
        return data
    }
}
