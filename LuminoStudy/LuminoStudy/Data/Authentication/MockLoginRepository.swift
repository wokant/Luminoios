import Foundation

actor MockLoginRepository: LoginRepository {
    private let demoEmail = "docente@demo.lumino"
    private let demoPassword = "LuminoDemo123!"

    func authenticate(_ credentials: LoginCredentials) async -> DemoLoginResult {
        try? await Task.sleep(for: .milliseconds(1_400))
        guard credentials.normalizedEmail == demoEmail,
              credentials.password == demoPassword else {
            return .rejected
        }
        return .accepted(role: .teacher)
    }
}

actor MockStartupRepository: StartupRepository {
    func resolveInitialRoute() async -> AppRoute {
        try? await Task.sleep(for: .milliseconds(850))
        return .login
    }
}
