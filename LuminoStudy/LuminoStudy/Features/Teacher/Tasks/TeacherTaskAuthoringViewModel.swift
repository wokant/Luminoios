import Combine
import Foundation

enum TeacherTaskAuthoringState: Equatable {
    case loading, editing, saving, saved(TeacherTask), conflict, uncertain, unavailable
}

enum TeacherTaskAuthoringValidation {
    static func selection(periodID: String, scaleID: String, options: TeacherTaskOptions) -> (period: String, scale: String) {
        let period = options.periods.first { $0.id == periodID && !$0.isClosed }?.id
            ?? options.periods.first { !$0.isClosed }?.id ?? ""
        let scale = options.scales.first { $0.id == scaleID }?.id ?? options.scales.first?.id ?? ""
        return (period, scale)
    }

    static func isValid(title: String, description: String, dueAt: String?, maxScore: String,
                        periodID: String, scaleID: String, options: TeacherTaskOptions) -> Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 150,
              description.count <= 10000,
              maxScore.range(of: #"^\d{1,6}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let score = Decimal(string: maxScore, locale: Locale(identifier: "en_US_POSIX")), score > 0,
              let scale = options.scales.first(where: { $0.id == scaleID }),
              let max = Decimal(string: scale.maximum), let min = Decimal(string: scale.minimum),
              score >= min, score <= max,
              options.periods.contains(where: { $0.id == periodID && !$0.isClosed }),
              dueAt == nil || ISO8601DateFormatter().date(from: dueAt!) != nil else { return false }
        return true
    }
}

@MainActor
final class TeacherTaskAuthoringViewModel: ObservableObject {
    @Published private(set) var state: TeacherTaskAuthoringState = .loading
    @Published private(set) var options: TeacherTaskOptions?
    @Published private(set) var reloaded: TeacherTask?
    private let repository: any TeacherTasksRepository
    private var scope: TeacherTasksScope?
    private var original: TeacherTask?
    private var requestID = UUID().uuidString.lowercased()
    private var pending: TeacherTaskCreate?
    private var pendingUpdate: TeacherTaskUpdate?
    private var pendingID: String?
    private var operation: Task<Void, Never>?
    private var revision = UUID()

    init(repository: any TeacherTasksRepository) { self.repository = repository }

    func open(_ scope: TeacherTasksScope, task: TeacherTask?) {
        clear()
        self.scope = scope
        original = task
        let revision = revision
        operation = Task { [weak self, repository] in
            do {
                let options = try await repository.options(schoolID: scope.schoolID, assignmentID: scope.assignmentID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.options = options
                self.state = .editing
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .unavailable
            }
        }
    }

    func save(title: String, description: String, dueAt: String?, maxScore: String, periodID: String, scaleID: String, publish: Bool) {
        guard state == .editing, let scope, let options,
              TeacherTaskAuthoringValidation.isValid(title: title, description: description, dueAt: dueAt,
                maxScore: maxScore, periodID: periodID, scaleID: scaleID, options: options) else { return }
        let revision = revision
        state = .saving
        let input = TeacherTaskCreate(requestId: requestID, teachingAssignmentId: scope.assignmentID,
            academicPeriodId: periodID, gradingScaleId: scaleID, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.isEmpty ? nil : description.trimmingCharacters(in: .whitespacesAndNewlines),
            dueAt: dueAt, maxScore: maxScore)
        let update = TeacherTaskUpdate(expectedUpdatedAt: original?.updatedAt ?? "", title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description, dueAt: dueAt, maxScore: maxScore, status: publish ? "PUBLISHED" : nil)
        let existingID = original?.id
        pending = existingID == nil ? input : nil
        pendingUpdate = existingID == nil ? nil : update
        pendingID = existingID ?? requestID
        operation = Task { [weak self, repository] in
            do {
                let result: TeacherTask
                if let existingID {
                    result = try await repository.update(schoolID: scope.schoolID, taskID: existingID, input: update)
                } else {
                    result = try await repository.create(schoolID: scope.schoolID, input: input)
                }
                guard result.teachingAssignment.id == scope.assignmentID else { throw HTTPClientError.invalidResponse }
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.pending = nil; self.pendingUpdate = nil; self.pendingID = nil
                self.state = .saved(result)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                if case HTTPClientError.http(statusCode: 409, error: _) = error {
                    self.state = .conflict
                } else {
                    self.state = .uncertain
                    self.reconcile()
                }
            }
        }
    }

    // Read only. A failed or inconclusive read never resends the write.
    func reconcile() {
        guard let scope, let id = pendingID, state == .uncertain || state == .conflict else { return }
        let revision = revision
        let conflict = state == .conflict
        state = .saving
        operation = Task { [weak self, repository] in
            let result = try? await repository.detail(schoolID: scope.schoolID, assignmentID: scope.assignmentID, taskID: id)
            guard !Task.isCancelled, let self, self.revision == revision else { return }
            if let result, !conflict, self.matches(result) {
                self.pending = nil; self.pendingUpdate = nil; self.pendingID = nil
                self.state = .saved(result)
            } else {
                if conflict, let result {
                    self.original = result
                    self.reloaded = result
                    self.pendingUpdate = nil; self.pendingID = nil
                    self.state = .editing
                } else { self.state = conflict ? .conflict : .uncertain }
            }
        }
    }

    private func matches(_ task: TeacherTask) -> Bool {
        if let input = pending {
            return task.id == input.requestId && task.title == input.title && task.description == input.description &&
                Self.sameDate(task.dueAt, input.dueAt) && Decimal(string: task.maxScore) == Decimal(string: input.maxScore) && task.status == "DRAFT"
        }
        if let update = pendingUpdate {
            return task.updatedAt != update.expectedUpdatedAt && task.title == update.title &&
                task.description == update.description && (update.dueAt == nil || Self.sameDate(task.dueAt, update.dueAt)) &&
                Decimal(string: task.maxScore) == update.maxScore.flatMap { Decimal(string: $0) } &&
                (update.status == nil || task.status == update.status)
        }
        return false
    }

    private static func sameDate(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        let formatter = ISO8601DateFormatter()
        let basic = formatter.date(from: lhs)
        let other = formatter.date(from: rhs)
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let first = basic ?? formatter.date(from: lhs), let second = other ?? formatter.date(from: rhs) else { return false }
        return abs(first.timeIntervalSince(second)) < 0.001
    }

    func acceptReload() -> TeacherTask? {
        guard state == .conflict, let original else { return nil }
        return original
    }

    func clear() {
        revision = UUID()
        operation?.cancel(); operation = nil
        scope = nil; original = nil; pending = nil; pendingUpdate = nil; pendingID = nil
        options = nil; reloaded = nil; state = .loading
        requestID = UUID().uuidString.lowercased()
    }
}
