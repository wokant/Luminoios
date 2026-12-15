import Testing
@testable import LuminoStudy

@MainActor
struct TeacherDashboardTests {
    @Test func permitsOnlyAssignmentsInAuthorizedContext() {
        let ref = TeacherAssignment.Reference(id: "synthetic", name: "Synthetic")
        let assignment = TeacherAssignment(id: "assignment", academicYear: ref, classroom: ref, subject: ref)
        let model = TeacherDashboardViewModel()
        let content = model.content(selectedID: "assignment", assignments: [assignment])!
        #expect(model.content(selectedID: "foreign", assignments: [assignment]) == nil)
        #expect(model.authorizedSelection("assignment", in: content) == "assignment")
        #expect(model.authorizedSelection("foreign", in: content) == nil)
    }
}
