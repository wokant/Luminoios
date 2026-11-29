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

    @Published private(set) var authenticatedUser: AuthenticatedUserSnapshot?

    private let repository: any AuthenticationRepository

    init(repository: any AuthenticationRepository) {
        self.repository = repository
    }

    func restoreSession() async {
        do {
            authenticatedUser = try await repository.restoreSession()
            if authenticatedUser != nil {
                statusMessage = "Sesión móvil restaurada. La navegación estará disponible en MOB.1.3."
                statusIsError = false
            }
        } catch let error as AuthenticationError {
            statusMessage = error.localizedDescription
            statusIsError = true
        } catch {
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
            statusIsError = true
        }
    }

    func submit() async {
        emailError = LoginInputValidation.emailError(for: email)
        passwordError = LoginInputValidation.passwordError(for: password)
        statusMessage = nil
        statusIsError = false
        guard emailError == nil, passwordError == nil else { return }

        isSubmitting = true
        defer { isSubmitting = false }
        do {
            authenticatedUser = try await repository.login(LoginCredentials(email: email, password: password))
            statusMessage = "Sesión móvil activa. La navegación estará disponible en MOB.1.3."
            statusIsError = false
            password = ""
        } catch let error as AuthenticationError {
            statusIsError = true
            statusMessage = error.localizedDescription
        } catch {
            statusIsError = true
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
        }
    }

    func logout() async {
        authenticatedUser = nil
        password = ""
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await repository.logout()
            authenticatedUser = nil
            password = ""
            statusMessage = "La sesión se cerró en este dispositivo."
            statusIsError = false
        } catch AuthenticationError.logoutRevocationPending {
            authenticatedUser = nil
            password = ""
            statusMessage = AuthenticationError.logoutRevocationPending.localizedDescription
            statusIsError = false
        } catch let error as AuthenticationError {
            authenticatedUser = nil
            password = ""
            statusMessage = error.localizedDescription
            statusIsError = true
        } catch {
            authenticatedUser = nil
            password = ""
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
            statusIsError = true
        }
    }

    func logoutAll() async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await repository.logoutAll()
            authenticatedUser = nil
            password = ""
            statusMessage = "Se revocaron los tokens de renovación activos de la cuenta. Los tokens de acceso vigentes pueden continuar hasta expirar."
            statusIsError = false
        } catch let error as AuthenticationError {
            authenticatedUser = nil
            password = ""
            statusMessage = error.localizedDescription
            statusIsError = true
        } catch {
            authenticatedUser = nil
            password = ""
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
            statusIsError = true
        }
    }
}
