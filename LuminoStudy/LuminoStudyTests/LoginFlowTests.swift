import Testing
@testable import LuminoStudy

struct LoginFlowTests {
    @MainActor
    @Test func validatesEmailAndRequiredPassword() {
        #expect(LoginInputValidation.emailError(for: "student@example.edu") == nil)
        #expect(LoginInputValidation.emailError(for: "not-an-email") != nil)
        #expect(LoginInputValidation.passwordError(for: "") == "Escribe tu contraseña.")
        #expect(LoginInputValidation.passwordError(for: "synthetic-pass") == nil)
    }

    @MainActor
    @Test func mockAcceptsOnlyItsSyntheticTeacherAccount() async {
        let repository = MockLoginRepository()
        let accepted = await repository.authenticate(LoginCredentials(email: "docente@demo.lumino", password: "LuminoDemo123!"))
        let rejected = await repository.authenticate(LoginCredentials(email: "student@demo.lumino", password: "LuminoDemo123!"))

        #expect(accepted == .accepted(role: .teacher))
        #expect(rejected == .rejected)
        #expect(MobileRole.allCases.map(\.rawValue) == ["STUDENT", "GUARDIAN", "TEACHER"])
    }
}
