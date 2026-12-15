import Foundation
import Testing
@testable import LuminoStudy

@MainActor
struct TeacherStudentsScheduleTests {
    @Test func rejectsMismatchedAssignmentScope() async {
        let ref = TeacherAssignment.Reference(id: "synthetic", name: "Synthetic")
        let assignment = TeacherAssignment(id: "authorized", academicYear: ref, classroom: ref, subject: ref)
        let model = TeacherStudentsScheduleViewModel(repository: EmptyTeacherAcademicRepository())
        let scope = TeacherAcademicScope(profileID: "teacher", schoolID: "school", assignmentID: "foreign",
                                         generation: .init(), page: .students)
        model.load(scope: scope, assignment: assignment)
        #expect(model.state == .error)
        #expect(model.visibleState(for: scope) == .loading)
    }
}

private struct EmptyTeacherAcademicRepository: TeacherStudentsScheduleRepository {
    func students(schoolID: String, assignmentID: String) async throws -> [TeacherStudent] { [] }
    func schedule(schoolID: String, assignment: TeacherAssignment) async throws -> [TeacherScheduleEntry] { [] }
}
