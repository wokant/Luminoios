import SwiftUI

struct ContentView: View {
    @State private var route: AppRoute = .splash
    private let startupRepository: any StartupRepository
    private let loginRepository: any LoginRepository

    init(
        startupRepository: any StartupRepository = MockStartupRepository(),
        loginRepository: any LoginRepository = MockLoginRepository()
    ) {
        self.startupRepository = startupRepository
        self.loginRepository = loginRepository
    }

    var body: some View {
        Group {
            switch route {
            case .splash:
                SplashView()
                    .task {
                        guard !ProcessInfo.processInfo.arguments.contains("--lumino-hold-splash") else { return }
                        route = await startupRepository.resolveInitialRoute()
                    }
            case .login:
                LoginView(viewModel: LoginViewModel(repository: loginRepository))
            }
        }
        .tint(LuminoColors.academicInteraction)
        .animation(.easeInOut(duration: 0.2), value: route)
    }
}

#Preview {
    ContentView()
}
