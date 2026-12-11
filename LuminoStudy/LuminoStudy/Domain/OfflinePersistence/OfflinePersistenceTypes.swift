import Foundation
import Darwin

nonisolated enum OfflineAcademicModule: String, Codable, CaseIterable, Sendable {
    case dashboard
    case subjects
    case schedule
    case grades
    case attendance

    var freshnessInterval: TimeInterval {
        switch self {
        case .subjects, .schedule: 24 * 60 * 60
        case .dashboard, .grades, .attendance: 15 * 60
        }
    }
}

/// The full access partition stays in memory and inside authenticated ciphertext.
/// Only its keyed digest is written as a SwiftData query index.
nonisolated struct OfflineSnapshotScope: Codable, Equatable, Hashable, Sendable {
    let userID: String
    let sessionID: String
    let deviceThumbprint: String
    let institutionID: String
    let role: String
    let studentID: String
    let contextRevision: String
    let module: OfflineAcademicModule
    let filters: [String: String]

    init(
        userID: String,
        sessionID: String,
        deviceThumbprint: String,
        institutionID: String,
        role: String,
        studentID: String,
        contextRevision: String,
        module: OfflineAcademicModule,
        filters: [String: String] = [:]
    ) throws {
        let identifiers = [userID, sessionID, institutionID, studentID]
        guard identifiers.allSatisfy({ UUID(uuidString: $0) != nil }),
              role == "STUDENT",
              contextRevision.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil,
              deviceThumbprint.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil,
              filters.keys.allSatisfy({ $0 == "academicYearId" || $0 == "academicPeriodId" }),
              filters.values.allSatisfy({ UUID(uuidString: $0) != nil }) else {
            throw OfflinePersistenceError.invalidContext
        }
        self.userID = userID.lowercased()
        self.sessionID = sessionID.lowercased()
        self.deviceThumbprint = deviceThumbprint
        self.institutionID = institutionID.lowercased()
        self.role = role
        self.studentID = studentID.lowercased()
        self.contextRevision = contextRevision
        self.module = module
        self.filters = filters.mapValues { $0.lowercased() }
    }

    var canonicalData: Data {
        let fields = [
            ("user", userID),
            ("session", sessionID),
            ("device", deviceThumbprint),
            ("institution", institutionID),
            ("role", role),
            ("student", studentID),
            ("revision", contextRevision),
            ("module", module.rawValue)
        ] + filters.sorted(by: { $0.key < $1.key }).map { ("filter.\($0.key)", $0.value) }

        var result = Data("lumino-offline-partition-v1".utf8)
        for (key, value) in fields {
            appendLengthPrefixed(Data(key.utf8), to: &result)
            appendLengthPrefixed(Data(value.precomposedStringWithCanonicalMapping.utf8), to: &result)
        }
        return result
    }

    private func appendLengthPrefixed(_ value: Data, to result: inout Data) {
        var count = UInt32(value.count).bigEndian
        withUnsafeBytes(of: &count) { result.append(contentsOf: $0) }
        result.append(value)
    }
}

nonisolated struct OfflineSnapshotDraft: Sendable {
    let scope: OfflineSnapshotScope
    let allowlistedPayload: Data

    init(scope: OfflineSnapshotScope, allowlistedPayload: Data) throws {
        guard !allowlistedPayload.isEmpty,
              allowlistedPayload.count <= 1_048_576 else {
            throw OfflinePersistenceError.invalidSnapshot
        }
        self.scope = scope
        self.allowlistedPayload = allowlistedPayload
    }
}

nonisolated struct OfflineStoredSnapshot: Sendable {
    let payload: Data
    let downloadedAt: Date
    let freshUntil: Date
    let retentionExpiresAt: Date
    let freshnessBootSessionID: String
    let freshnessAnchorUptime: TimeInterval
    let freshnessRemainingAtAnchor: TimeInterval

    /// Freshness is measured only with the same boot's monotonic clock. Wall-clock
    /// changes cannot make an expired snapshot fresh again.
    func isFresh(using clock: any OfflineMonotonicClock) -> Bool {
        guard clock.bootSessionID == freshnessBootSessionID,
              clock.uptime >= freshnessAnchorUptime else { return false }
        return clock.uptime - freshnessAnchorUptime < freshnessRemainingAtAnchor
    }
}

/// Identity recovered only from a verified JWS in an authenticated encrypted envelope.
nonisolated struct OfflineAuthorizedContext: Equatable, Hashable, Sendable {
    let userID: String
    let sessionID: String
    let deviceThumbprint: String
    let institutionID: String
    let role: String
    let studentID: String
    let contextRevision: String
    let grantID: String
    let backendValidatedAt: Date

    init(scope: OfflineSnapshotScope, grantID: String, backendValidatedAt: Date) {
        userID = scope.userID
        sessionID = scope.sessionID
        deviceThumbprint = scope.deviceThumbprint
        institutionID = scope.institutionID
        role = scope.role
        studentID = scope.studentID
        contextRevision = scope.contextRevision
        self.grantID = grantID
        self.backendValidatedAt = backendValidatedAt
    }
}

nonisolated struct OfflineAuthorizedSnapshotAccess: Sendable {
    let context: OfflineAuthorizedContext
    let scopes: [OfflineSnapshotScope]
    let authorizationValidFor: TimeInterval
}

nonisolated enum OfflinePersistenceError: Error, Equatable, Sendable {
    case invalidContext
    case invalidSnapshot
    case unavailableProtection
    case keyUnavailable
    case cryptographicFailure
    case invalidGrant
    case expiredGrant
    case authorizationRevalidationRequired
    case offlineAccessBlocked
    case contextMismatch
    case expiredSnapshot
    case storageFailure
    case unsupportedSchema
}

nonisolated struct OfflineKeyMaterial: Sendable {
    let dataEncryptionKey: Data
    let partitionIndexKey: Data
}

nonisolated protocol OfflineKeyVault: Sendable {
    func partitionTag(for scope: OfflineSnapshotScope) async throws -> Data
    func existingPartitionTag(for scope: OfflineSnapshotScope) async throws -> Data?
    func keys(for partitionTag: Data) async throws -> OfflineKeyMaterial
    func existingKeys(for partitionTag: Data) async throws -> OfflineKeyMaterial?
    func invalidate(partitionTag: Data) async throws
    func invalidateAll() async throws
    func devicePublicJWK() async throws -> OfflinePublicJWK
    func signDeviceProof(_ payload: Data) async throws -> Data
}

nonisolated struct OfflinePublicJWK: Codable, Equatable, Sendable {
    let kty: String
    let crv: String
    let x: String
    let y: String
}

nonisolated protocol OfflineMonotonicClock: Sendable {
    var uptime: TimeInterval { get }
    var bootSessionID: String? { get }
}

nonisolated struct SystemOfflineMonotonicClock: OfflineMonotonicClock {
    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var bootSessionID: String? {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &bootTime, &size, nil, 0) == 0 else { return nil }
        return "\(bootTime.tv_sec):\(bootTime.tv_usec)"
    }
}
