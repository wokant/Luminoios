import CryptoKit
import Foundation

nonisolated struct OfflineGrantModuleClaim: Codable, Sendable {
    let module: String
    let methods: [String]
    let filters: [String: String]
}

nonisolated struct OfflineGrantClaims: Codable, Sendable {
    struct Confirmation: Codable, Sendable { let jkt: String }

    let iss: String
    let aud: String
    let v: Int
    let jti: String
    let iat: Int64
    let nbf: Int64
    let exp: Int64
    let sub: String
    let sid: String
    let cnf: Confirmation
    let schoolId: String
    let role: String
    let studentId: String
    let authVersion: Int
    let contextRevision: String
    let modules: [OfflineGrantModuleClaim]
    let scope: String
}

nonisolated struct OfflineGrantVerificationKey: Codable, Sendable {
    let kid: String
    let kty: String
    let crv: String
    let x: String
    let y: String
    let alg: String
    let use: String
}

nonisolated struct OfflineGrantKeySet: Codable, Sendable {
    let keys: [OfflineGrantVerificationKey]
}

/// Created only after an ES256 grant and its context have been verified.
nonisolated struct OfflineGrantReceipt: Codable, Sendable {
    let compactJWS: String
    let bootSessionID: String
    let receivedAtUptime: TimeInterval
    let backendValidatedAt: Int64
    let claims: OfflineGrantClaims
    let verificationKey: OfflineGrantVerificationKey
}

nonisolated struct OfflineGrantVerifier: Sendable {
    private let clock: any OfflineMonotonicClock

    init(clock: any OfflineMonotonicClock = SystemOfflineMonotonicClock()) {
        self.clock = clock
    }

    static func thumbprint(for jwk: OfflinePublicJWK) -> String {
        guard jwk.kty == "EC", jwk.crv == "P-256",
              decodeBase64URL(jwk.x)?.count == 32,
              decodeBase64URL(jwk.y)?.count == 32 else { return "" }
        let canonical = "{\"crv\":\"P-256\",\"kty\":\"EC\",\"x\":\"\(jwk.x)\",\"y\":\"\(jwk.y)\"}"
        return Data(SHA256.hash(data: Data(canonical.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    func verifyOnline(
        _ compactJWS: String,
        keySet: OfflineGrantKeySet,
        expectedScope: OfflineSnapshotScope,
        backendIssuedAt: Date
    ) throws -> OfflineGrantReceipt {
        guard let bootSessionID = clock.bootSessionID else {
            throw OfflinePersistenceError.unavailableProtection
        }
        let (claims, verificationKey) = try verifySignatureAndClaims(compactJWS, keySet: keySet)
        let backendSeconds = Int64(backendIssuedAt.timeIntervalSince1970)
        guard abs(claims.iat - backendSeconds) <= 120,
              claims.nbf <= backendSeconds,
              claims.exp > backendSeconds else {
            throw OfflinePersistenceError.invalidGrant
        }
        try validateContext(claims, scope: expectedScope)
        return OfflineGrantReceipt(
            compactJWS: compactJWS,
            bootSessionID: bootSessionID,
            receivedAtUptime: clock.uptime,
            backendValidatedAt: backendSeconds,
            claims: claims,
            verificationKey: verificationKey
        )
    }

    func verifyForOfflineUse(
        _ receipt: OfflineGrantReceipt,
        expectedScope: OfflineSnapshotScope
    ) throws -> TimeInterval {
        guard let bootSessionID = clock.bootSessionID,
              bootSessionID == receipt.bootSessionID,
              clock.uptime >= receipt.receivedAtUptime else {
            throw OfflinePersistenceError.unavailableProtection
        }
        let (claims, _) = try verifySignatureAndClaims(
            receipt.compactJWS,
            keySet: OfflineGrantKeySet(keys: [receipt.verificationKey])
        )
        try validateContext(claims, scope: expectedScope)
        guard claims.jti == receipt.claims.jti,
              claims.iat == receipt.claims.iat,
              claims.exp == receipt.claims.exp,
              abs(claims.iat - receipt.backendValidatedAt) <= 120,
              claims.nbf <= receipt.backendValidatedAt,
              claims.exp > receipt.backendValidatedAt else {
            throw OfflinePersistenceError.invalidGrant
        }
        let elapsed = clock.uptime - receipt.receivedAtUptime
        let lifetime = TimeInterval(min(claims.exp - receipt.backendValidatedAt, 8 * 60 * 60))
        guard elapsed < lifetime else { throw OfflinePersistenceError.expiredGrant }
        return lifetime - elapsed
    }

    private func verifySignatureAndClaims(
        _ compactJWS: String,
        keySet: OfflineGrantKeySet
    ) throws -> (OfflineGrantClaims, OfflineGrantVerificationKey) {
        guard compactJWS.utf8.count <= 8_192 else { throw OfflinePersistenceError.invalidGrant }
        let parts = compactJWS.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let headerData = Self.decodeBase64URL(String(parts[0])),
              let payloadData = Self.decodeBase64URL(String(parts[1])),
              let signatureData = Self.decodeBase64URL(String(parts[2])),
              signatureData.count == 64 else {
            throw OfflinePersistenceError.invalidGrant
        }

        let headerValue = try JSONSerialization.jsonObject(with: headerData)
        guard let header = headerValue as? [String: Any],
              Set(header.keys) == Set(["alg", "kid", "typ"]),
              header["alg"] as? String == "ES256",
              header["typ"] as? String == "lumino-offline-grant+jwt",
              let kid = header["kid"] as? String,
              let jwk = keySet.keys.first(where: { $0.kid == kid }),
              jwk.kty == "EC", jwk.crv == "P-256", jwk.alg == "ES256", jwk.use == "sig",
              let x = Self.decodeBase64URL(jwk.x), x.count == 32,
              let y = Self.decodeBase64URL(jwk.y), y.count == 32 else {
            throw OfflinePersistenceError.invalidGrant
        }

        var x963 = Data([0x04])
        x963.append(x)
        x963.append(y)
        let publicKey = try P256.Signing.PublicKey(x963Representation: x963)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: signatureData)
        let signingInput = Data("\(parts[0]).\(parts[1])".utf8)
        guard publicKey.isValidSignature(signature, for: signingInput) else {
            throw OfflinePersistenceError.invalidGrant
        }

        let payloadValue = try JSONSerialization.jsonObject(with: payloadData)
        guard let payload = payloadValue as? [String: Any],
              Set(payload.keys) == Set([
                "iss", "aud", "v", "jti", "iat", "nbf", "exp", "sub", "sid", "cnf",
                "schoolId", "role", "studentId", "authVersion", "contextRevision", "modules", "scope"
              ]) else {
            throw OfflinePersistenceError.invalidGrant
        }
        let claims = try JSONDecoder().decode(OfflineGrantClaims.self, from: payloadData)
        guard claims.iss == "lumino-backend",
              claims.aud == "lumino-mobile-offline",
              claims.v == 1,
              claims.scope == "READ_ONLY_LOCAL",
              claims.role == "STUDENT",
              claims.authVersion >= 0,
              Self.isUUID(claims.jti), Self.isUUID(claims.sub), Self.isUUID(claims.sid),
              Self.isUUID(claims.schoolId), Self.isUUID(claims.studentId),
              claims.iat > 0, claims.nbf >= claims.iat, claims.exp > claims.iat,
              claims.exp - claims.iat <= 8 * 60 * 60,
              claims.contextRevision.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil,
              claims.cnf.jkt.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil,
              !claims.modules.isEmpty, claims.modules.count <= OfflineAcademicModule.allCases.count else {
            throw OfflinePersistenceError.invalidGrant
        }
        var seen = Set<String>()
        for module in claims.modules {
            guard OfflineAcademicModule(rawValue: module.module) != nil,
                  seen.insert(module.module).inserted,
                  module.methods == ["GET"],
                  module.filters.keys.allSatisfy({ $0 == "academicYearId" || $0 == "academicPeriodId" }),
                  module.filters.values.allSatisfy(Self.isUUID) else {
                throw OfflinePersistenceError.invalidGrant
            }
        }
        guard let verifiedKey = keySet.keys.first(where: { $0.kid == kid }) else {
            throw OfflinePersistenceError.invalidGrant
        }
        return (claims, verifiedKey)
    }

    private func validateContext(_ claims: OfflineGrantClaims, scope: OfflineSnapshotScope) throws {
        guard claims.sub == scope.userID,
              claims.sid == scope.sessionID,
              claims.cnf.jkt == scope.deviceThumbprint,
              claims.schoolId == scope.institutionID,
              claims.role == scope.role,
              claims.studentId == scope.studentID,
              claims.contextRevision == scope.contextRevision,
              claims.modules.contains(where: {
                  $0.module == scope.module.rawValue && $0.methods == ["GET"] && $0.filters == scope.filters
              }) else {
            throw OfflinePersistenceError.contextMismatch
        }
    }

    private static func isUUID(_ value: String) -> Bool {
        UUID(uuidString: value) != nil
    }

    private static func decodeBase64URL(_ value: String) -> Data? {
        guard !value.isEmpty,
              value.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else { return nil }
        let standard = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = standard + String(repeating: "=", count: (4 - standard.count % 4) % 4)
        guard let decoded = Data(base64Encoded: padded), Self.encodeBase64URL(decoded) == value else { return nil }
        return decoded
    }

    private static func encodeBase64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
