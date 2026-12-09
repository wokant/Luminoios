#if DEBUG
import CryptoKit
import Foundation

/// Opt-in UI-test-only grant source. It signs a deterministic synthetic authorization
/// in memory and is never included in Release or the default app composition.
actor UITestOfflineGrantReceiptSource: OfflineGrantReceiptSource {
    private let signingKey = P256.Signing.PrivateKey()
    private let keyID = "ios-offline-ui-test-v1"
    private let keyVault: any OfflineKeyVault
    private var receipts: [PortalContext: OfflineGrantReceipt] = [:]

    init(keyVault: any OfflineKeyVault = KeychainOfflineKeyVault()) {
        self.keyVault = keyVault
    }

    func receipt(for module: OfflineAcademicModule, matching hint: PortalContext) async -> OfflineGrantReceipt? {
        guard hint.role == .student,
              module == .subjects || module == .schedule else { return nil }
        do {
            let scope = try await makeScope(module: module, hint: hint)
            if let existing = receipts[hint] {
                try OfflineGrantVerifier().verifyForOfflineUse(existing, expectedScope: scope)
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
            receipts[hint] = receipt
            return receipt
        } catch {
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

    private func makeScope(module: OfflineAcademicModule, hint: PortalContext) async throws -> OfflineSnapshotScope {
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
            module: module
        )
    }

    private func sign(scope: OfflineSnapshotScope, issuedAt: Int64) throws -> String {
        let header: [String: Any] = ["alg": "ES256", "kid": keyID, "typ": "lumino-offline-grant+jwt"]
        let modules: [[String: Any]] = [
            ["module": OfflineAcademicModule.subjects.rawValue, "methods": ["GET"], "filters": [:]],
            ["module": OfflineAcademicModule.schedule.rawValue, "methods": ["GET"], "filters": [:]]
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
}
#endif
