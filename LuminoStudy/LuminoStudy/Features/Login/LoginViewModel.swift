import Foundation
import Combine

@MainActor
final class LoginViewModel: ObservableObject {
    typealias AuthenticationChangeHandler = @MainActor (AuthenticatedUserSnapshot?) -> Void
    @Published var email = ""
    @Published var password = ""
    @Published var isPasswordVisible = false
    @Published private(set) var isSubmitting = false
    @Published private(set) var emailError: String?
    @Published private(set) var passwordError: String?
    @Published private(set) var statusMessage: String?
    @Published private(set) var statusIsError = false
    @Published private(set) var requiresInternetConnection = false

    @Published private(set) var authenticatedUser: AuthenticatedUserSnapshot?

    private let repository: any AuthenticationRepository
    private let onAuthenticationChange: AuthenticationChangeHandler
    init(
        repository: any AuthenticationRepository,
        onAuthenticationChange: @escaping AuthenticationChangeHandler = { _ in }
    ) {
        self.repository = repository
        self.onAuthenticationChange = onAuthenticationChange
    }

    func restoreSession() async {
        do {
            authenticatedUser = try await repository.restoreSession()
            requiresInternetConnection = false
            onAuthenticationChange(authenticatedUser)
            if authenticatedUser != nil {
                statusMessage = "Sesión móvil restaurada."
                statusIsError = false
            }
        } catch let error as AuthenticationError {
            if isConnectivityFailure(error) {
                requiresInternetConnection = true
                statusMessage = nil
                return
            }
            requiresInternetConnection = false
            statusMessage = error.localizedDescription
            statusIsError = true
        } catch {
            requiresInternetConnection = true
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
            statusIsError = true
        }
    }

    func retrySessionValidation() async {
        await restoreSession()
    }

    private func isConnectivityFailure(_ error: AuthenticationError) -> Bool {
        switch error {
        case .networkUnavailable, .timedOut, .rateLimited:
            true
        case .server(let statusCode):
            statusCode == 429 || (500..<600).contains(statusCode)
        default:
            false
        }
    }

    func submit() async {
        emailError = LoginInputValidation.emailError(for: email)
        passwordError = LoginInputValidation.passwordError(for: password)
        statusMessage = nil
        statusIsError = false
        requiresInternetConnection = false
        guard emailError == nil, passwordError == nil else { return }

        isSubmitting = true
        defer { isSubmitting = false }
        do {
            authenticatedUser = try await repository.login(LoginCredentials(email: email, password: password))
            onAuthenticationChange(authenticatedUser)
            statusMessage = "Sesión móvil activa."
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
        password = ""
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await repository.logout()
            setAuthenticatedUser(nil)
            statusMessage = "La sesión se cerró en este dispositivo."
            statusIsError = false
        } catch AuthenticationError.logoutRevocationPending {
            setAuthenticatedUser(nil)
            statusMessage = AuthenticationError.logoutRevocationPending.localizedDescription
            statusIsError = false
        } catch let error as AuthenticationError {
            let currentSession = await repository.currentUser()
            setAuthenticatedUser(currentSession)
            statusMessage = error.localizedDescription
            statusIsError = true
        } catch {
            let currentSession = await repository.currentUser()
            setAuthenticatedUser(currentSession)
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
            statusIsError = true
        }
    }

    func logoutAll() async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await repository.logoutAll()
            setAuthenticatedUser(nil)
            statusMessage = "Se revocaron los tokens de renovación activos de la cuenta. Los tokens de acceso vigentes pueden continuar hasta expirar."
            statusIsError = false
        } catch let error as AuthenticationError {
            setAuthenticatedUser(await repository.currentUser())
            statusMessage = error.localizedDescription
            statusIsError = true
        } catch {
            setAuthenticatedUser(await repository.currentUser())
            statusMessage = AuthenticationError.networkUnavailable.localizedDescription
            statusIsError = true
        }
    }

    func resetAfterSessionExpiration() {
        setAuthenticatedUser(nil)
        password = ""
        statusMessage = AuthenticationError.sessionExpired.localizedDescription
        statusIsError = true
    }

    private func setAuthenticatedUser(_ snapshot: AuthenticatedUserSnapshot?) {
        authenticatedUser = snapshot
        onAuthenticationChange(snapshot)
    }
}
