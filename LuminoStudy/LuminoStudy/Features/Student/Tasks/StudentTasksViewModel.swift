import Combine
import Foundation
import CryptoKit
import Security

struct StudentTasksScope: Equatable {
    let profileID: String
    let schoolID: String
    let generation: UUID
}

enum StudentTasksState: Equatable {
    case loading, empty, list([StudentTaskSummary]), connectionRequired, error
}

enum StudentTaskDetailState: Equatable {
    case loading, content(StudentTaskDetail), connectionRequired, error
}

enum StudentTaskResultState: Equatable {
    case loading, content(StudentTaskResult), error
}

enum StudentTaskSubmissionState: Equatable {
    case editing, sending, checking, confirmed, uncertain, rejected
}

struct StudentTaskWriteKey: Hashable {
    let profile: String
    let school: String
    let year: String
    let task: String
}

// Persist only a one-way key for an outstanding write. A failed store blocks sending.
protocol StudentTaskWriteStore: Sendable {
    func contains(_ key: StudentTaskWriteKey) throws -> Bool
    func claim(_ key: StudentTaskWriteKey) throws -> Bool
    func remove(_ key: StudentTaskWriteKey) throws
}

struct KeychainStudentTaskWriteStore: StudentTaskWriteStore {
    private var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.wokant.LuminoStudy.pending-student-task-write"]
    }

    private func query(_ key: StudentTaskWriteKey) throws -> [String: Any] {
        let data = try JSONEncoder().encode([key.profile, key.school, key.year, key.task])
        var result = base
        result[kSecAttrAccount as String] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return result
    }

    func contains(_ key: StudentTaskWriteKey) throws -> Bool {
        var lookup = try query(key)
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw KeychainTokenStoreError.readFailed(status) }
        return true
    }

    func claim(_ key: StudentTaskWriteKey) throws -> Bool {
        var item = try query(key)
        item[kSecValueData as String] = Data([1])
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem { return false }
        guard status == errSecSuccess else { throw KeychainTokenStoreError.writeFailed(status) }
        return true
    }

    func remove(_ key: StudentTaskWriteKey) throws {
        let status = SecItemDelete(try query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainTokenStoreError.deleteFailed(status)
        }
    }
}

@MainActor
final class StudentTasksViewModel: ObservableObject {
    @Published private(set) var state: StudentTasksState = .loading
    @Published private(set) var years: [StudentTaskYear] = []
    @Published private(set) var selectedYear: String?
    @Published private(set) var detailState: StudentTaskDetailState = .loading
    @Published private(set) var submissionState: StudentTaskSubmissionState = .editing
    private let writeStore: any StudentTaskWriteStore
    @Published private(set) var resultState: StudentTaskResultState = .loading
    private var resultRequest: Task<Void, Never>?
    private var resultRevision = UUID()
    private var writeRequest: Task<Void, Never>?
    private var detailRequest: Task<Void, Never>?
    private var detailRevision = UUID()
    private var detailID: String?
    private let repository: any StudentTasksRepository
    private var scope: StudentTasksScope?
    private var revision = UUID()
    private var request: Task<Void, Never>?

    init(repository: any StudentTasksRepository, writeStore: any StudentTaskWriteStore = KeychainStudentTaskWriteStore()) {
        self.repository = repository
        self.writeStore = writeStore
    }

    func visibleState(for scope: StudentTasksScope) -> StudentTasksState { self.scope == scope ? state : .loading }
    func visibleYears(for scope: StudentTasksScope) -> [StudentTaskYear] { self.scope == scope ? years : [] }
    func visibleYear(for scope: StudentTasksScope) -> String? { self.scope == scope ? selectedYear : nil }

    func load(_ scope: StudentTasksScope, online: Bool) {
        clear()
        self.scope = scope
        guard online else { state = .connectionRequired; return }
        let revision = revision
        request = Task { [weak self, repository] in
            do {
                let years = try await repository.years(schoolID: scope.schoolID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.years = years
                let current = years.filter(\.isCurrent)
                let year = current.count == 1 ? current.first : (years.count == 1 ? years.first : nil)
                guard let year else { self.state = .empty; return }
                self.select(year.id, scope: scope)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = Self.failure(error)
            }
        }
    }

    func select(_ yearID: String, scope: StudentTasksScope) {
        guard self.scope == scope, years.contains(where: { $0.id == yearID }) else { return }
        clearDetail()
        request?.cancel()
        revision = UUID()
        let revision = revision
        selectedYear = yearID
        state = .loading
        request = Task { [weak self, repository] in
            do {
                let rows = try await repository.list(schoolID: scope.schoolID, yearID: yearID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = rows.isEmpty ? .empty : .list(rows)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = Self.failure(error)
            }
        }
    }

    func visibleDetail(for scope: StudentTasksScope, taskID: String) -> StudentTaskDetailState {
        self.scope == scope && detailID == taskID ? detailState : .loading
    }

    func loadDetail(_ taskID: String, scope: StudentTasksScope, online: Bool) {
        clearDetail()
        guard self.scope == scope, let year = selectedYear,
              case let .list(rows) = state, rows.contains(where: { $0.id == taskID }) else { return }
        detailID = taskID
        guard online else { detailState = .connectionRequired; return }
        let revision = detailRevision
        detailRequest = Task { [weak self, repository] in
            do {
                let detail = try await repository.detail(schoolID: scope.schoolID, yearID: year, taskID: taskID)
                guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
                self.detailState = .content(detail)
                let key = StudentTaskWriteKey(profile: scope.profileID, school: scope.schoolID, year: year, task: taskID)
                if (try? self.writeStore.contains(key)) != false {
                    if ["SUBMITTED", "GRADED"].contains(detail.status) {
                        try? self.writeStore.remove(key)
                        self.submissionState = .confirmed
                    } else {
                        self.submissionState = .uncertain
                    }
                }
            } catch {
                guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
                self.detailState = Self.failure(error) == .connectionRequired ? .connectionRequired : .error
            }
        }
    }

    func submit(_ text: String, scope: StudentTasksScope, taskID: String, online: Bool) {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard online, self.scope == scope, detailID == taskID, let year = selectedYear,
              case let .content(task) = detailState, task.status == "PENDING", !task.periodClosed,
              submissionState == .editing || submissionState == .rejected,
              !content.isEmpty, content.count <= 10000, Self.beforeDeadline(task.dueAt) else { return }
        let key = StudentTaskWriteKey(profile: scope.profileID, school: scope.schoolID, year: year, task: taskID)
        guard (try? writeStore.claim(key)) == true else { submissionState = .uncertain; return }
        submissionState = .sending
        let revision = detailRevision
        writeRequest = Task { [weak self, repository] in
            do {
                _ = try await repository.submit(schoolID: scope.schoolID, yearID: year, taskID: taskID, content: content)
                guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
                // Keep the marker until a read confirms the server state on reopening.
                self.submissionState = .confirmed
            } catch {
                guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
                if case HTTPClientError.http(let status, _) = error, [400, 401, 403, 404, 422].contains(status) {
                    try? self.writeStore.remove(key)
                    self.submissionState = .rejected
                } else {
                    self.submissionState = .uncertain
                    self.reconcile(scope: scope, taskID: taskID, online: online)
                }
            }
        }
    }

    func reconcile(scope: StudentTasksScope, taskID: String, online: Bool) {
        guard online, self.scope == scope, detailID == taskID, let year = selectedYear,
              submissionState == .uncertain else { return }
        submissionState = .checking
        let revision = detailRevision
        let key = StudentTaskWriteKey(profile: scope.profileID, school: scope.schoolID, year: year, task: taskID)
        writeRequest = Task { [weak self, repository] in
            let detail = try? await repository.detail(schoolID: scope.schoolID, yearID: year, taskID: taskID)
            guard !Task.isCancelled, let self, self.detailRevision == revision else { return }
            if let detail, ["SUBMITTED", "GRADED"].contains(detail.status) {
                try? self.writeStore.remove(key)
                self.detailState = .content(detail)
                self.submissionState = .confirmed
            } else {
                self.submissionState = .uncertain
            }
        }
    }

    private static func beforeDeadline(_ value: String?) -> Bool {
        guard let value else { return true }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        return date.map { $0 >= Date() } ?? false
    }

    func visibleResult(for scope: StudentTasksScope, taskID: String) -> StudentTaskResultState {
        self.scope == scope && detailID == taskID ? resultState : .loading
    }

    func loadResult(scope: StudentTasksScope, taskID: String) {
        guard self.scope == scope, detailID == taskID, let year = selectedYear else { return }
        resultRequest?.cancel()
        resultRevision = UUID()
        let revision = resultRevision
        resultState = .loading
        resultRequest = Task { [weak self, repository] in
            do {
                let result = try await repository.result(schoolID: scope.schoolID, yearID: year, taskID: taskID)
                guard !Task.isCancelled, let self, self.resultRevision == revision, self.scope == scope,
                      self.detailID == taskID else { return }
                self.resultState = .content(result)
            } catch {
                guard !Task.isCancelled, let self, self.resultRevision == revision else { return }
                self.resultState = .error
            }
        }
    }

    func clearDetail() {
        resultRequest?.cancel()
        resultRequest = nil
        resultRevision = UUID()
        resultState = .loading
        writeRequest?.cancel()
        writeRequest = nil
        submissionState = .editing
        detailRevision = UUID()
        detailRequest?.cancel()
        detailRequest = nil
        detailID = nil
        detailState = .loading
    }

    func clear() {
        clearDetail()
        revision = UUID()
        request?.cancel()
        request = nil
        scope = nil
        years = []
        selectedYear = nil
        state = .loading
    }

    private static func failure(_ error: Error) -> StudentTasksState {
        switch error {
        case HTTPClientError.networkUnavailable, HTTPClientError.timedOut,
             AuthenticationError.networkUnavailable, AuthenticationError.timedOut: return .connectionRequired
        default: return .error
        }
    }
}
