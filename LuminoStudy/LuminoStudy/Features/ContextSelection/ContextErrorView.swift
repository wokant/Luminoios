import SwiftUI

struct ContextErrorView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var router: AppRouter

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(LuminoColors.dangerText)
                .accessibilityHidden(true)
            Text("No pudimos verificar tu contexto")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(LocalizedStringKey(router.statusMessage ?? AuthenticationError.networkUnavailable.localizedDescription))
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("contextErrorMessage")
            Button {
                router.retryContextResolution()
            } label: {
                Label("Reintentar", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("retryContextButton")
            Button("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                router.logout()
            }
            .buttonStyle(.bordered)
            .tint(LuminoColors.destructiveActionText(for: colorScheme))
            .accessibilityIdentifier("contextLogoutButton")
        }
        .frame(maxWidth: 460)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .navigationBarBackButtonHidden(true)
        .accessibilityIdentifier("contextErrorScreen")
    }
}

#if DEBUG
#Preview("Error al verificar contexto") {
    ContextErrorPreviewHost()
}
#endif
