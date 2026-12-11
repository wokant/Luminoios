#if DEBUG
import CryptoKit
import Foundation

/// Sends only allowlisted boolean signals to the run-owned loopback proxy.
/// No claims, identifiers, payloads, tokens, or cryptographic material are sent.
enum UITestOfflinePersistenceDiagnostics {
    static let suitePrefix = "com.wokant.LuminoStudy.uitest.offline-context."
    private static let allowedEventFields: [String: Set<String>] = [
        "grant_receipt_verified": ["valid", "expectedScope"],
        "snapshot_save_result": ["processLeaseEnabled", "contextMatches", "expectedScope", "saveSucceeded"],
        "snapshot_read_result": ["scopeMatched", "authorized", "decryptionSucceeded"],
        "snapshot_payload_decode": ["payloadDecoded"],
        "subjects_request_returned": ["requestCancelled", "generationCurrent"],
        "subjects_view_model_outcome": ["requestReturned", "requestCancelled", "requestFailed", "generationCurrent", "stateApplied"],
    ]

    static func record(event: String, fields: [String: Bool]) async {
        let process = ProcessInfo.processInfo
        guard process.arguments.contains("--ui-test-offline-persistence-diagnostics"),
              let expectedFields = allowedEventFields[event],
              Set(fields.keys) == expectedFields,
              let suiteName = process.environment["LUMINO_UI_TEST_CONTEXT_SUITE"],
              isSyntheticSuite(suiteName),
              let runID = process.environment["LUMINO_UI_TEST_RUN_ID"],
              runID.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil,
              let endpointString = process.environment["LUMINO_UI_TEST_OFFLINE_DIAGNOSTIC_URL"],
              let endpoint = URL(string: endpointString),
              let baseURL = process.environment["LUMINO_API_BASE_URL"].flatMap(URL.init(string:)),
              endpoint.scheme == "http", endpoint.host == "127.0.0.1",
              endpoint.port == baseURL.port,
              endpoint.path == "/__test-controls__/offline-diagnostic/\(runID)" else { return }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 2
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["event": event, "fields": fields], options: [.sortedKeys])
        guard request.httpBody != nil else { return }
        _ = try? await URLSession.shared.data(for: request)
    }

    private static func isSyntheticSuite(_ suiteName: String) -> Bool {
        guard suiteName.hasPrefix(suitePrefix) else { return false }
        return UUID(uuidString: String(suiteName.dropFirst(suitePrefix.count))) != nil
    }
}

nonisolated struct StaleGradesUITestMonotonicClock: OfflineMonotonicClock {
    private let systemClock = SystemOfflineMonotonicClock()

    var uptime: TimeInterval { systemClock.uptime + 16 * 60 }
    var bootSessionID: String? { systemClock.bootSessionID }
}

/// Test-only presentation clock used to cross Dashboard freshness without
/// changing grant validation, snapshot retention, or snapshot writes.
nonisolated struct StaleDashboardUITestMonotonicClock: OfflineMonotonicClock {
    private let systemClock = SystemOfflineMonotonicClock()

    var uptime: TimeInterval { systemClock.uptime + 16 * 60 }
    var bootSessionID: String? { systemClock.bootSessionID }
}

/// Opt-in UI-test-only grant source. It signs a deterministic synthetic authorization
/// in memory and is never included in Release or the default app composition.
actor UITestOfflineGrantReceiptSource: OfflineGrantReceiptSource {
    private struct ReceiptKey: Hashable {
        let module: OfflineAcademicModule
        let context: PortalContext
        let filterKey: String
    }

    private let signingKey: P256.Signing.PrivateKey
    private let keyID = "ios-offline-ui-test-v1"
    private let keyVault: any OfflineKeyVault
    private var receipts: [ReceiptKey: OfflineGrantReceipt] = [:]

    init(contextSuiteName: String, keyVault: any OfflineKeyVault = KeychainOfflineKeyVault()) {
        signingKey = Self.syntheticSigningKey(contextSuiteName: contextSuiteName)
        self.keyVault = keyVault
    }

    private static func syntheticSigningKey(contextSuiteName: String) -> P256.Signing.PrivateKey {
        var counter: UInt64 = 0
        while true {
            var seed = Data("lumino-ui-test-offline-grant|\(contextSuiteName)|".utf8)
            seed.append(contentsOf: withUnsafeBytes(of: counter.bigEndian, Array.init))
            let candidate = Data(SHA256.hash(data: seed))
            if let key = try? P256.Signing.PrivateKey(rawRepresentation: candidate) { return key }
            counter &+= 1
        }
    }

    func receipt(
        for module: OfflineAcademicModule,
        filters: [String: String],
        matching hint: PortalContext
    ) async -> OfflineGrantReceipt? {
        guard hint.role == .student,
              module == .dashboard || module == .subjects || module == .schedule || module == .grades || module == .attendance else { return nil }
        do {
            let scope = try await makeScope(module: module, filters: filters, hint: hint)
            let receiptKey = ReceiptKey(module: module, context: hint, filterKey: Self.canonicalFilterKey(filters))
            if let existing = receipts[receiptKey] {
                _ = try OfflineGrantVerifier().verifyForOfflineUse(existing, expectedScope: scope)
                await UITestOfflinePersistenceDiagnostics.record(
                    event: "grant_receipt_verified",
                    fields: ["valid": true, "expectedScope": true]
                )
                return existing
            }
            let now = Int64(Date().timeIntervalSince1970)
            let compactJWS = try sign(scope: scope, issuedAt: now)
            let receipt = try OfflineGrantVerifier().verifyOnline(
                compactJWS,
                keySet: OfflineGrantKeySet(keys: [verificationKey]),
                expectedScope: scope,
                backendIssuedAt: Date(timeIntervalSince1970: TimeInterval(now))
            )
            receipts[receiptKey] = receipt
            await UITestOfflinePersistenceDiagnostics.record(
                event: "grant_receipt_verified",
                fields: ["valid": true, "expectedScope": true]
            )
            return receipt
        } catch {
            await UITestOfflinePersistenceDiagnostics.record(
                event: "grant_receipt_verified",
                fields: ["valid": false, "expectedScope": false]
            )
            return nil
        }
    }

    private var verificationKey: OfflineGrantVerificationKey {
        let publicBytes = signingKey.publicKey.x963Representation
        return OfflineGrantVerificationKey(
            kid: keyID,
            kty: "EC",
            crv: "P-256",
            x: Self.base64URL(publicBytes.subdata(in: 1..<33)),
            y: Self.base64URL(publicBytes.subdata(in: 33..<65)),
            alg: "ES256",
            use: "sig"
        )
    }

    private func makeScope(
        module: OfflineAcademicModule,
        filters: [String: String],
        hint: PortalContext
    ) async throws -> OfflineSnapshotScope {
        let deviceKey = try await keyVault.devicePublicJWK()
        let revisionData = Data("ios-offline-ui-test-v1|\(hint.profileID)|\(hint.schoolID)".utf8)
        let contextRevision = Self.base64URL(Data(SHA256.hash(data: revisionData)))
        return try OfflineSnapshotScope(
            userID: hint.profileID,
            sessionID: "66666666-6666-4666-8666-666666666666",
            deviceThumbprint: OfflineGrantVerifier.thumbprint(for: deviceKey),
            institutionID: hint.schoolID,
            role: hint.role.rawValue,
            studentID: "55555555-5555-4555-8555-555555555555",
            contextRevision: contextRevision,
            module: module,
            filters: filters
        )
    }

    private func sign(scope: OfflineSnapshotScope, issuedAt: Int64) throws -> String {
        let header: [String: Any] = ["alg": "ES256", "kid": keyID, "typ": "lumino-offline-grant+jwt"]
        let modules: [[String: Any]] = [
            ["module": scope.module.rawValue, "methods": ["GET"], "filters": scope.filters]
        ]
        let claims: [String: Any] = [
            "iss": "lumino-backend",
            "aud": "lumino-mobile-offline",
            "v": 1,
            "jti": UUID().uuidString.lowercased(),
            "iat": issuedAt,
            "nbf": issuedAt,
            "exp": issuedAt + 8 * 60 * 60,
            "sub": scope.userID,
            "sid": scope.sessionID,
            "cnf": ["jkt": scope.deviceThumbprint],
            "schoolId": scope.institutionID,
            "role": scope.role,
            "studentId": scope.studentID,
            "authVersion": 1,
            "contextRevision": scope.contextRevision,
            "modules": modules,
            "scope": "READ_ONLY_LOCAL"
        ]
        let encodedHeader = Self.base64URL(try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys]))
        let encodedClaims = Self.base64URL(try JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys]))
        let signingInput = Data("\(encodedHeader).\(encodedClaims)".utf8)
        let signature = try signingKey.signature(for: signingInput).rawRepresentation
        return "\(encodedHeader).\(encodedClaims).\(Self.base64URL(signature))"
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func canonicalFilterKey(_ filters: [String: String]) -> String {
        filters.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
    }
}
#endif
