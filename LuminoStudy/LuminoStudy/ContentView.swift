import SwiftUI

struct ContentView: View {
    @State private var route: AppRoute = .splash
    @StateObject private var loginViewModel: LoginViewModel

    init(authenticationRepository override: (any AuthenticationRepository)? = nil) {
        let repository: any AuthenticationRepository
        if let override {
            repository = override
        } else {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-auth-fixture") {
                repository = UITestAuthenticationRepository()
            } else {
                repository = Self.makeDefaultRepository()
            }
            #else
            repository = Self.makeDefaultRepository()
            #endif
        }
        _loginViewModel = StateObject(wrappedValue: LoginViewModel(repository: repository))
    }

    private static func makeDefaultRepository() -> any AuthenticationRepository {
        do {
            return try MobileAppDependencies.makeAuthenticationRepository()
        } catch {
            return UnconfiguredAuthenticationRepository()
        }
    }

    var body: some View {
        Group {
            switch route {
            case .splash:
                SplashView()
                    .task {
                        guard !ProcessInfo.processInfo.arguments.contains("--lumino-hold-splash") else { return }
                        try? await Task.sleep(for: .milliseconds(850))
                        await loginViewModel.restoreSession()
                        route = .login
                    }
            case .login:
                LoginView(viewModel: loginViewModel)
            }
        }
        .tint(LuminoColors.academicInteraction)
        .animation(.easeInOut(duration: 0.2), value: route)
    }
}

#Preview {
    ContentView(authenticationRepository: UnconfiguredAuthenticationRepository())
}

actor UnconfiguredAuthenticationRepository: AuthenticationRepository {
    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        throw AuthenticationError.networkUnavailable
    }

    func restoreSession() async throws -> AuthenticatedUserSnapshot? {
        throw AuthenticationError.networkUnavailable
    }
    func currentUser() async -> AuthenticatedUserSnapshot? { nil }
    func logout() async throws { }
    func logoutAll() async throws { }
}

#if DEBUG
private actor UITestAuthenticationRepository: AuthenticationRepository {
    private var user: AuthenticatedUserSnapshot?

    func login(_ credentials: LoginCredentials) async throws -> AuthenticatedUserSnapshot {
        try? await Task.sleep(for: .milliseconds(500))
        guard credentials.normalizedEmail != "invalid@demo.lumino", credentials.password.count >= 12 else {
            throw AuthenticationError.invalidCredentials
        }
        let school = MobileSchool(
            id: "00000000-0000-0000-0000-000000000001",
            name: "Institución sintética",
            isActive: true
        )
        let membership = MobileMembership(schoolId: school.id, status: "ACTIVE", school: school)
        let role = MobileRoleAssignment(role: .teacher, schoolId: school.id)
        let profile = MobileUserProfile(
            id: "00000000-0000-0000-0000-000000000002",
            email: credentials.normalizedEmail,
            firstName: "Cuenta",
            lastName: "Sintética",
            phone: nil,
            status: "ACTIVE"
        )
        let snapshot = AuthenticatedUserSnapshot(
            profile: profile,
            memberships: [membership],
            roles: [role],
            expiresIn: "fixture"
        )
        user = snapshot
        return snapshot
    }

    func restoreSession() async throws -> AuthenticatedUserSnapshot? { user }
    func currentUser() async -> AuthenticatedUserSnapshot? { user }
    func logout() async throws { user = nil }
    func logoutAll() async throws { user = nil }
}
#endif
