import Combine
import Foundation

enum TeacherTaskGradeState: Equatable {
    case editing, saving, saved, conflict, uncertain, unavailable
}

@MainActor
final class TeacherTaskGradeViewModel: ObservableObject {
    @Published private(set) var state: TeacherTaskGradeState = .editing
    @Published private(set) var latest: TeacherTaskSubmission?
    private let repository: any TeacherTasksRepository
    private var scope: TeacherTasksScope?
    private var task: TeacherTask?
    private var submission: TeacherTaskSubmission?
    private var pending: TeacherTaskGradeWrite?
    private var operation: Task<Void, Never>?
    private var revision = UUID()

    init(repository: any TeacherTasksRepository) { self.repository = repository }

    func open(_ scope: TeacherTasksScope, task: TeacherTask, submission: TeacherTaskSubmission) {
        clear()
        guard task.teachingAssignment.id == scope.assignmentID else { state = .unavailable; return }
        self.scope = scope
        self.task = task
        self.submission = submission
    }

    @discardableResult
    func save(score: String, feedback: String) -> Bool {
        guard state == .editing, let scope, let task, let submission,
              task.status == "PUBLISHED", !task.academicPeriod.isClosed,
              score.range(of: #"^\d{1,6}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: score), let min = Decimal(string: task.gradingScale.minimum),
              let max = Decimal(string: task.gradingScale.maximum), let taskMax = Decimal(string: task.maxScore),
              value >= min, value <= max, value <= taskMax, feedback.count <= 1000 else { return false }
        let text = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = TeacherTaskGradeWrite(enrollmentId: submission.enrollmentId, submissionId: submission.id,
            expectedGradeUpdatedAt: submission.grade?.updatedAt, score: score, feedback: text.isEmpty ? nil : text)
        pending = input
        state = .saving
        let revision = revision
        operation = Task { [weak self, repository] in
            do {
                let result = try await repository.grade(schoolID: scope.schoolID, taskID: task.id, input: input)
                guard Decimal(string: result.score) == value, result.feedback == input.feedback else { throw HTTPClientError.invalidResponse }
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.pending = nil
                self.state = .saved
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                if case HTTPClientError.http(statusCode: 409, error: _) = error { self.state = .conflict }
                else { self.state = .uncertain; self.reconcile() }
            }
        }
        return true
    }

    // Read-only recovery. A conflict or uncertain write never causes an automatic resend.
    func reconcile() {
        guard let scope, let task, let submission, let pending, state == .uncertain || state == .conflict else { return }
        let conflict = state == .conflict
        let revision = revision
        state = .saving
        operation = Task { [weak self, repository] in
            let rows = try? await repository.submissions(schoolID: scope.schoolID, assignmentID: scope.assignmentID, taskID: task.id)
            guard !Task.isCancelled, let self, self.revision == revision else { return }
            let row = rows?.first { $0.id == submission.id && $0.enrollmentId == submission.enrollmentId }
            if !conflict, let grade = row?.grade, Decimal(string: grade.score) == Decimal(string: pending.score),
               grade.feedback == pending.feedback, grade.updatedAt != pending.expectedGradeUpdatedAt {
                self.pending = nil
                self.state = .saved
            } else {
                self.latest = row
                self.state = conflict ? .conflict : .uncertain
            }
        }
    }

    func acceptLatestAfterConflict() {
        guard state == .conflict, let latest else { return }
        submission = latest
        pending = nil
        state = .editing
    }

    func clear() {
        revision = UUID()
        operation?.cancel(); operation = nil
        scope = nil; task = nil; submission = nil; pending = nil; latest = nil
        state = .editing
    }
}
