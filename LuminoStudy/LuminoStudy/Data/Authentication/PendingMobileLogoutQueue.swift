import Foundation
import Security

nonisolated struct PendingMobileLogout: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let refreshToken: String
    let expiresAt: Date
    var retryCount: Int
    var nextAttemptAt: Date
}

nonisolated protocol PendingMobileLogoutStore: Sendable {
    func pending(now: Date) throws -> [PendingMobileLogout]
    func enqueue(refreshToken: String, now: Date) throws -> UUID
    func recordFailure(id: UUID, now: Date) throws -> TimeInterval
    func remove(id: UUID) throws
}

nonisolated struct KeychainPendingMobileLogoutStore: PendingMobileLogoutStore {
    static let retention: TimeInterval = 24 * 60 * 60
    static let maximumEntries = 8

    private let service: String
    private let account = "pending-mobile-logouts"

    init(service: String = "com.wokant.LuminoStudy.pending-mobile-logout") {
        self.service = service
    }

    func pending(now: Date) throws -> [PendingMobileLogout] {
        let entries = try readEntries().filter { $0.expiresAt > now }
        try replaceEntries(entries)
        return entries
    }

    func enqueue(refreshToken: String, now: Date) throws -> UUID {
        var entries = try readEntries().filter { $0.expiresAt > now }
        if let existingEntry = entries.first(where: { $0.refreshToken == refreshToken }) {
            try replaceEntries(entries)
            return existingEntry.id
        }
        guard entries.count < Self.maximumEntries else {
            throw PendingMobileLogoutQueueError.capacityReached
        }

        let id = UUID()
        entries.append(PendingMobileLogout(
            id: id,
            refreshToken: refreshToken,
            expiresAt: now.addingTimeInterval(Self.retention),
            retryCount: 0,
            nextAttemptAt: now
        ))
        try replaceEntries(entries)
        return id
    }

    func remove(id: UUID) throws {
        let entries = try readEntries().filter { $0.id != id }
        try replaceEntries(entries)
    }

    func recordFailure(id: UUID, now: Date) throws -> TimeInterval {
        var entries = try readEntries().filter { $0.expiresAt > now }
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            try replaceEntries(entries)
            throw PendingMobileLogoutQueueError.entryExpired
        }
        entries[index].retryCount += 1
        let delay = min(300, pow(2, Double(min(entries[index].retryCount, 9))))
        entries[index].nextAttemptAt = now.addingTimeInterval(delay)
        try replaceEntries(entries)
        return delay
    }

    private func readEntries() throws -> [PendingMobileLogout] {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return []
        }
        guard status == errSecSuccess,
              let data = result as? Data else {
            throw KeychainTokenStoreError.readFailed(status)
        }
        do {
            return try JSONDecoder().decode([PendingMobileLogout].self, from: data)
        } catch {
            throw PendingMobileLogoutQueueError.corruptData
        }
    }

    private func replaceEntries(_ entries: [PendingMobileLogout]) throws {
        guard !entries.isEmpty else {
            let status = SecItemDelete(baseQuery as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainTokenStoreError.deleteFailed(status)
            }
            return
        }

        let data: Data
        do {
            data = try JSONEncoder().encode(entries)
        } catch {
            throw PendingMobileLogoutQueueError.encodingFailed
        }

        let status = SecItemUpdate(
            baseQuery as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if status == errSecSuccess {
            return
        }
        guard status == errSecItemNotFound else {
            throw KeychainTokenStoreError.writeFailed(status)
        }

        var insertQuery = baseQuery
        insertQuery[kSecValueData as String] = data
        insertQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let insertStatus = SecItemAdd(insertQuery as CFDictionary, nil)
        guard insertStatus == errSecSuccess else {
            throw KeychainTokenStoreError.writeFailed(insertStatus)
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }
}

nonisolated enum PendingMobileLogoutQueueError: Error, Equatable, Sendable {
    case capacityReached
    case corruptData
    case encodingFailed
    case entryExpired
}
