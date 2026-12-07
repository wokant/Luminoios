import CryptoKit
import Foundation
import Security

actor KeychainOfflineKeyVault: OfflineKeyVault {
    private let service: String
    private let indexAccount = "offline-index-v1"
    private let deviceKeyTag: Data

    init(bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "com.wokant.LuminoStudy") {
        service = "\(bundleIdentifier).offline-persistence"
        deviceKeyTag = Data("\(bundleIdentifier).offline-pop.es256.v1".utf8)
    }

    func partitionTag(for scope: OfflineSnapshotScope) async throws -> Data {
        Self.partitionTag(scope: scope, indexKey: try loadOrCreateSecret(account: indexAccount))
    }

    func existingPartitionTag(for scope: OfflineSnapshotScope) async throws -> Data? {
        guard let indexKey = try readSecret(account: indexAccount) else { return nil }
        return Self.partitionTag(scope: scope, indexKey: indexKey)
    }

    func keys(for partitionTag: Data) async throws -> OfflineKeyMaterial {
        guard partitionTag.count == 32 else { throw OfflinePersistenceError.invalidContext }
        let indexKey = try loadOrCreateSecret(account: indexAccount)
        let partitionAccount = "dek-v1-\(Self.hex(partitionTag))"
        let dataKey = try loadOrCreateSecret(account: partitionAccount)
        return OfflineKeyMaterial(dataEncryptionKey: dataKey, partitionIndexKey: indexKey)
    }

    func existingKeys(for partitionTag: Data) async throws -> OfflineKeyMaterial? {
        guard partitionTag.count == 32, let indexKey = try readSecret(account: indexAccount) else { return nil }
        guard let dataKey = try readSecret(account: "dek-v1-\(Self.hex(partitionTag))") else { return nil }
        return OfflineKeyMaterial(dataEncryptionKey: dataKey, partitionIndexKey: indexKey)
    }

    func invalidate(partitionTag: Data) async throws {
        guard partitionTag.count == 32 else { throw OfflinePersistenceError.invalidContext }
        try deleteSecret(account: "dek-v1-\(Self.hex(partitionTag))")
    }

    func invalidateAll() async throws {
        try deleteSecret(account: indexAccount)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw OfflinePersistenceError.keyUnavailable
        }
        let keyQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag as String: deviceKeyTag
        ]
        let keyStatus = SecItemDelete(keyQuery as CFDictionary)
        guard keyStatus == errSecSuccess || keyStatus == errSecItemNotFound else {
            throw OfflinePersistenceError.keyUnavailable
        }
    }

    func devicePublicJWK() async throws -> OfflinePublicJWK {
        let privateKey = try loadOrCreateDevicePrivateKey()
        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let representation = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
              representation.count == 65,
              representation.first == 0x04 else {
            throw OfflinePersistenceError.cryptographicFailure
        }
        return OfflinePublicJWK(
            kty: "EC",
            crv: "P-256",
            x: Self.base64URL(representation.subdata(in: 1..<33)),
            y: Self.base64URL(representation.subdata(in: 33..<65))
        )
    }

    func signDeviceProof(_ payload: Data) async throws -> Data {
        let privateKey = try loadOrCreateDevicePrivateKey()
        var error: Unmanaged<CFError>?
        guard let derSignature = SecKeyCreateSignature(
            privateKey,
            .ecdsaSignatureMessageX962SHA256,
            payload as CFData,
            &error
        ) as Data? else {
            throw OfflinePersistenceError.cryptographicFailure
        }
        do {
            return try P256.Signing.ECDSASignature(derRepresentation: derSignature).rawRepresentation
        } catch {
            throw OfflinePersistenceError.cryptographicFailure
        }
    }

    private func loadOrCreateSecret(account: String) throws -> Data {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let readStatus = SecItemCopyMatching(query as CFDictionary, &result)
        if readStatus == errSecSuccess, let data = result as? Data, data.count == 32 { return data }
        guard readStatus == errSecItemNotFound else { throw OfflinePersistenceError.unavailableProtection }

        var bytes = Data(count: 32)
        let randomStatus = bytes.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, baseAddress)
        }
        guard randomStatus == errSecSuccess else { throw OfflinePersistenceError.cryptographicFailure }
        query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
            kSecValueData as String: bytes
        ]
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            var retryResult: CFTypeRef?
            let retryStatus = SecItemCopyMatching([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ] as CFDictionary, &retryResult)
            guard retryStatus == errSecSuccess, let existing = retryResult as? Data, existing.count == 32 else {
                throw OfflinePersistenceError.keyUnavailable
            }
            return existing
        }
        guard addStatus == errSecSuccess else { throw OfflinePersistenceError.unavailableProtection }
        return bytes
    }

    private func deleteSecret(account: String) throws {
        let status = SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw OfflinePersistenceError.keyUnavailable
        }
    }

    private func readSecret(account: String) throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ] as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data, data.count == 32 else {
            throw OfflinePersistenceError.unavailableProtection
        }
        return data
    }

    private func loadOrCreateDevicePrivateKey() throws -> SecKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag as String: deviceKeyTag,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let result, CFGetTypeID(result) == SecKeyGetTypeID() {
            return unsafeBitCast(result, to: SecKey.self)
        }
        guard status == errSecItemNotFound else { throw OfflinePersistenceError.unavailableProtection }

        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            [.privateKeyUsage],
            &accessError
        ) else {
            throw OfflinePersistenceError.unavailableProtection
        }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: deviceKeyTag,
                kSecAttrAccessControl as String: access
            ]
        ]
        var createError: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &createError) else {
            throw OfflinePersistenceError.unavailableProtection
        }
        return key
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private static func partitionTag(scope: OfflineSnapshotScope, indexKey: Data) -> Data {
        let digest = HMAC<SHA256>.authenticationCode(for: scope.canonicalData, using: SymmetricKey(data: indexKey))
        return Data(digest)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
