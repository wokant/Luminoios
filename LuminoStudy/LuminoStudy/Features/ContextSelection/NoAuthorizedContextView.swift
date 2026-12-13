import SwiftUI

struct NoAuthorizedContextView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var router: AppRouter

    var body: some View {
        VStack(spacing: 18) {
            BrandLogoView()
                .frame(width: 88, height: 70)
                .accessibilityHidden(true)
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                .accessibilityHidden(true)
            Text("No hay un contexto disponible")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(LocalizedStringKey(router.statusMessage ?? "Tu cuenta no tiene una institución activa con un perfil móvil vigente."))
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("noContextMessage")
            Button {
                router.retryContextResolution()
            } label: {
                Label("Volver a verificar", systemImage: "arrow.clockwise")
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
        .accessibilityIdentifier("noAuthorizedContextScreen")
    }
}

#if DEBUG
#Preview("Sin contexto autorizado") {
    NoAuthorizedContextPreviewHost()
}
#endif
