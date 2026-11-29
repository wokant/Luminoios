import Foundation
import Combine

@MainActor
final class LoginViewModel: ObservableObject {
    @Published var email = ""
    @Published var password = ""
    @Published var isPasswordVisible = false
    @Published private(set) var isSubmitting = false
    @Published private(set) var emailError: String?
    @Published private(set) var passwordError: String?
    @Published private(set) var statusMessage: String?
    @Published private(set) var statusIsError = false

    private let repository: any LoginRepository

    init(repository: any LoginRepository) {
        self.repository = repository
    }

    func submit() async {
        emailError = LoginInputValidation.emailError(for: email)
        passwordError = LoginInputValidation.passwordError(for: password)
        statusMessage = nil
        statusIsError = false
        guard emailError == nil, passwordError == nil else { return }

        isSubmitting = true
        defer { isSubmitting = false }
        let result = await repository.authenticate(LoginCredentials(email: email, password: password))
        switch result {
        case let .accepted(role):
            statusMessage = "Acceso de demostración como \(role.displayName.lowercased()). No se creó una sesión real."
        case .rejected:
            statusIsError = true
            statusMessage = "Datos de demostración no reconocidos. Revisa el ejemplo local de desarrollo."
        }
    }
}
