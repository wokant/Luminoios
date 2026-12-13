import SwiftUI

struct InstitutionSelectionView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var router: AppRouter

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BrandLogoView()
                    .frame(width: 88, height: 70)
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Selecciona tu institución")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Solo aparecen las instituciones y perfiles que siguen vinculados a tu cuenta.")
                        .font(.body)
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let profile = router.snapshot?.profile {
                    Text("\(profile.firstName) \(profile.lastName)")
                        .font(.subheadline)
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("contextAuthenticatedUserName")
                }

                VStack(spacing: 12) {
                    ForEach(router.availableInstitutions) { institution in
                        Button {
                            router.selectInstitution(institution.id)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "building.2.crop.circle")
                                    .font(.title3)
                                    .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                                    .frame(width: 42, height: 42)
                                    .background(LuminoColors.selectedSurface(for: colorScheme), in: Circle())
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(institution.school.name)
                                        .font(.headline)
                                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                                        .multilineTextAlignment(.leading)
                                    HStack(spacing: 4) {
                                        ForEach(Array(institution.roles.enumerated()), id: \.offset) { item in
                                            if item.offset > 0 { Text("·") }
                                            Text(LocalizedStringKey(item.element.displayName))
                                        }
                                    }
                                    .font(.subheadline)
                                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                                    .accessibilityHidden(true)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1)
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            Text("Seleccionar institución:")
                                + Text(verbatim: " \(institution.school.name)")
                        )
                        .accessibilityHint("Verifica de nuevo los perfiles disponibles en esta institución.")
                        .accessibilityIdentifier("institutionOption-\(institution.id)")
                    }
                }

                if let statusMessage = router.statusMessage {
                    statusMessageView(statusMessage)
                }

                logoutButton
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .accessibilityIdentifier("institutionSelectionScreen")
    }

    private var logoutButton: some View {
        ContextActionButton(
            title: "Cerrar sesión",
            systemImage: "rectangle.portrait.and.arrow.right",
            identifier: "contextLogoutButton",
            iconColor: LuminoColors.destructiveActionText(for: colorScheme),
            action: { router.logout() }
        )
    }

    private func statusMessageView(_ message: String) -> some View {
        Label(LocalizedStringKey(message), systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("contextStatusMessage")
    }

}

#if DEBUG
#Preview("Selección de institución · ES · claro") {
    InstitutionSelectionPreviewHost().preferredColorScheme(.light)
}

#Preview("Selección de institución · EN · oscuro") {
    InstitutionSelectionPreviewHost().environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}

#endif
