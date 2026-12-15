import Combine
import Foundation

struct TeacherGradesScope: Equatable {
    let profileID: String
    let schoolID: String
    let assignmentID: String
    let generation: UUID
}

enum TeacherGradesState: Equatable {
    case loading
    case content(TeacherGradebook)
    case saving(TeacherGradebook)
    case uncertain(TeacherGradebook?)
    case error
}

@MainActor
final class TeacherGradesViewModel: ObservableObject {
    @Published private(set) var state: TeacherGradesState = .loading
    private let repository: any TeacherGradesRepository
    private var scope: TeacherGradesScope?
    private var revision = UUID()
    private var task: Task<Void, Never>?

    init(repository: any TeacherGradesRepository) { self.repository = repository }

    func visibleState(for scope: TeacherGradesScope) -> TeacherGradesState {
        self.scope == scope ? state : .loading
    }

    func load(_ scope: TeacherGradesScope) {
        clear()
        self.scope = scope
        let revision = revision
        task = Task { [weak self, repository] in
            do {
                let book = try await repository.load(schoolID: scope.schoolID, assignmentID: scope.assignmentID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .content(book)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .error
            }
        }
    }

    func save(assessmentID: String, enrollmentID: String, score: String, comment: String?, reason: String?) {
        guard let scope, case let .content(book) = state,
              let assessment = book.assessments.first(where: { $0.id == assessmentID }),
              let period = book.periods.first(where: { $0.id == assessment.academicPeriodId }), !period.isClosed,
              let student = book.students.first(where: { $0.id == enrollmentID }),
              let value = Decimal(string: score, locale: Locale(identifier: "en_US_POSIX")),
              let minimum = Decimal(string: assessment.gradingScale.minimum),
              let maximum = Decimal(string: assessment.gradingScale.maximum),
              let maxScore = Decimal(string: assessment.maxScore),
              score.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              value >= minimum, value <= maximum, value <= maxScore,
              (comment?.count ?? 0) <= 500, (reason?.count ?? 0) <= 300 else { return }
        let existing = student.grades.first { $0.assessmentId == assessmentID }
        guard existing == nil || !(reason?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) else { return }
        let write = TeacherGradeWrite(assessmentId: assessmentID, enrollmentId: enrollmentID, score: score,
                                      comment: comment, reason: reason, expectedUpdatedAt: existing?.updatedAt)
        state = .saving(book)
        let revision = revision
        task = Task { [weak self, repository] in
            do {
                let receipt = try await repository.save(schoolID: scope.schoolID, write: write)
                guard receipt.assessmentId == assessmentID, receipt.enrollmentId == enrollmentID,
                      Decimal(string: receipt.score) == value else { throw HTTPClientError.invalidResponse }
                let refreshed = try await repository.load(schoolID: scope.schoolID, assignmentID: scope.assignmentID)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .content(refreshed)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                // A write may have reached the server. Read once and never resend.
                let refreshed = try? await repository.load(schoolID: scope.schoolID, assignmentID: scope.assignmentID)
                guard !Task.isCancelled, self.revision == revision else { return }
                if let grade = refreshed?.students.first(where: { $0.id == enrollmentID })?.grades.first(where: { $0.assessmentId == assessmentID }),
                   Decimal(string: grade.score) == value, grade.comment == comment {
                    self.state = .content(refreshed!)
                } else {
                    self.state = .uncertain(refreshed)
                }
            }
        }
    }

    func clear() {
        revision = UUID()
        task?.cancel()
        task = nil
        scope = nil
        state = .loading
    }
}
