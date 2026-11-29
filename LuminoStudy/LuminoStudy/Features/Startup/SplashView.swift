import SwiftUI

struct SplashView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 22) {
            BrandLogoView()
                .frame(width: 164, height: 129)
                .accessibilityHidden(true)

            ProgressView()
                .tint(LuminoColors.loadingIndicator(for: colorScheme))
                .accessibilityLabel("Cargando Lumino Study")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("splashScreen")
    }
}
