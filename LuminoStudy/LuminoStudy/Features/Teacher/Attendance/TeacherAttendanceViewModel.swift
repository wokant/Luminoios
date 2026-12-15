import Combine
import Foundation

struct TeacherAttendanceScope: Equatable {
    let profileID: String
    let schoolID: String
    let assignmentID: String
    let generation: UUID
}

enum TeacherAttendanceState: Equatable {
    case loading
    case content(TeacherAttendanceBook)
    case saving
    case uncertain
    case error
}

@MainActor
final class TeacherAttendanceViewModel: ObservableObject {
    @Published private(set) var state: TeacherAttendanceState = .loading
    private let repository: any TeacherAttendanceRepository
    private var scope: TeacherAttendanceScope?
    private var date = ""
    private var revision = UUID()
    private var task: Task<Void, Never>?

    init(repository: any TeacherAttendanceRepository) { self.repository = repository }

    func visibleState(for scope: TeacherAttendanceScope, date: String) -> TeacherAttendanceState {
        self.scope == scope && self.date == date ? state : .loading
    }

    func load(_ scope: TeacherAttendanceScope, date: String) {
        clear()
        self.scope = scope
        self.date = date
        let revision = revision
        task = Task { [weak self, repository] in
            do {
                let book = try await repository.load(schoolID: scope.schoolID, assignmentID: scope.assignmentID, date: date)
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .content(book)
            } catch {
                guard !Task.isCancelled, let self, self.revision == revision else { return }
                self.state = .error
            }
        }
    }

    func save(enrollmentID: String, status: TeacherAttendanceStatus, note: String?) {
        guard let scope, case let .content(book) = state,
              book.writable, let student = book.students.first(where: { $0.id == enrollmentID }),
              (note?.count ?? 0) <= 500 else { return }
        let effectiveNote = note ?? student.record?.note
        let write = TeacherAttendanceWrite(teachingAssignmentId: scope.assignmentID, date: date, records: [
            .init(enrollmentId: enrollmentID, status: status, note: effectiveNote, expectedUpdatedAt: student.record?.updatedAt)
        ])
        state = .saving
        let revision = revision
        task = Task { [weak self, repository, date] in
            do {
                let receipts = try await repository.save(schoolID: scope.schoolID, write: write)
                guard receipts.count == 1, receipts[0].enrollmentId == enrollmentID,
                      receipts[0].status == status, receipts[0].note == effectiveNote else { throw HTTPClientError.invalidResponse }
            } catch {
                // The request may have reached the server. Never resend.
            }
            guard !Task.isCancelled, let self, self.revision == revision else { return }
            let refreshed = try? await repository.load(schoolID: scope.schoolID, assignmentID: scope.assignmentID, date: date)
            guard !Task.isCancelled, self.revision == revision else { return }
            if let refreshed, let record = refreshed.students.first(where: { $0.id == enrollmentID })?.record,
               record.status == status, record.note == effectiveNote {
                self.state = .content(refreshed)
            } else {
                self.state = .uncertain
            }
        }
    }

    func clear() {
        revision = UUID()
        task?.cancel()
        task = nil
        scope = nil
        date = ""
        state = .loading
    }
}
