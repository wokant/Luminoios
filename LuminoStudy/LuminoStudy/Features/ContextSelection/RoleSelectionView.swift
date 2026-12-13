import SwiftUI

struct RoleSelectionView: View {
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
                    Text("Selecciona tu espacio")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let school = router.selectedInstitution?.school.name {
                        Text(school)
                            .font(.headline)
                            .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Solo puedes entrar con un perfil móvil autorizado.")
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
                    ForEach(router.availableRoles, id: \.self) { role in
                        Button {
                            router.selectRole(role)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: icon(for: role))
                                    .font(.title3)
                                    .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                                    .frame(width: 42, height: 42)
                                    .background(LuminoColors.selectedSurface(for: colorScheme), in: Circle())
                                    .accessibilityHidden(true)
                                Text(LocalizedStringKey(role.displayName))
                                    .font(.headline)
                                    .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                                    .accessibilityHidden(true)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                            .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1)
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(roleAccessibilityLabel(for: role))
                        .accessibilityHint("Verifica de nuevo que este perfil siga asignado.")
                        .accessibilityIdentifier("roleOption-\(role.rawValue)")
                    }
                }

                if let statusMessage = router.statusMessage {
                    Label(LocalizedStringKey(statusMessage), systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("contextStatusMessage")
                }

                VStack(alignment: .leading, spacing: 12) {
                    changeInstitutionButton
                    logoutButton
                }
            }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .accessibilityIdentifier("roleSelectionScreen")
    }

    private func icon(for role: MobileRole) -> String {
        switch role {
        case .student: "graduationcap"
        case .guardian: "person.2"
        case .teacher: "person.crop.rectangle.stack"
        }
    }

    private func roleAccessibilityLabel(for role: MobileRole) -> LocalizedStringKey {
        switch role {
        case .student: "Abrir portal de estudiante"
        case .guardian: "Abrir portal de acudiente"
        case .teacher: "Abrir portal de profesor"
        }
    }

    private var changeInstitutionButton: some View {
        ContextActionButton(
            title: "Cambiar institución",
            systemImage: "building.2",
            identifier: "changeInstitutionButton",
            iconColor: LuminoColors.interactiveText(for: colorScheme),
            action: { router.showInstitutionSelection() }
        )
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
}

#if DEBUG
#Preview("Selección de rol") {
    RoleSelectionPreviewHost()
}
#endif
