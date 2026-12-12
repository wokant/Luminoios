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

private struct ContextActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: LocalizedStringKey
    let systemImage: String
    let identifier: String
    let iconColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.body)
                    .foregroundStyle(iconColor)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body)
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(LuminoColors.canvas(for: colorScheme), in: Capsule())
        .overlay {
            Capsule().stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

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
#Preview("Selección de institución · ES · claro") {
    InstitutionSelectionPreviewHost().preferredColorScheme(.light)
}

#Preview("Selección de institución · EN · oscuro") {
    InstitutionSelectionPreviewHost().environment(\.locale, Locale(identifier: "en")).preferredColorScheme(.dark)
}

#Preview("Selección de rol") {
    RoleSelectionPreviewHost()
}
#endif
