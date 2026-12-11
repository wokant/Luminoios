import SwiftUI

struct LoginView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: LoginViewModel
    @State private var isRecoveryNoticePresented = false
    @State private var isLogoutAllConfirmationPresented = false
    @FocusState private var focusedField: Field?
    @ScaledMetric(relativeTo: .caption) private var eyebrowFontSize: CGFloat = 12
    @ScaledMetric(relativeTo: .largeTitle) private var headingFontSize: CGFloat = 30
    @ScaledMetric(relativeTo: .footnote) private var fieldLabelFontSize: CGFloat = 14
    @ScaledMetric(relativeTo: .footnote) private var interactiveFontSize: CGFloat = 14
    @ScaledMetric(relativeTo: .headline) private var sessionTitleFontSize: CGFloat = 18

    private enum Field: Hashable {
        case email
        case password
    }

    init(viewModel: LoginViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                BrandLogoView()
                    .frame(width: 112, height: 88)
                    .padding(.top, 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 24) {
                    header
                    form
                    Text("El acceso y los permisos son gestionados por tu institución.")
                        .font(.footnote)
                        .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .padding(24)
                .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(colorScheme == .dark ? Color(hexValue: 0x334155) : Color(hexValue: 0xE2E8F0), lineWidth: 1)
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.06), radius: 20, x: 0, y: 8)
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(LuminoColors.canvas(for: colorScheme).ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .alert("Recuperación de contraseña", isPresented: $isRecoveryNoticePresented) {
            Button("Entendido", role: .cancel) { }
        } message: {
            Text("La recuperación de contraseña no está disponible en esta fase.")
        }
        .confirmationDialog("Cerrar todas las sesiones", isPresented: $isLogoutAllConfirmationPresented, titleVisibility: .visible) {
            Button("Cerrar todas las sesiones", role: .destructive) {
                Task { await viewModel.logoutAll() }
            }
            Button("Cancelar", role: .cancel) { }
        } message: {
            Text("Se revocarán los tokens de renovación activos de la cuenta. Los tokens de acceso vigentes pueden continuar hasta expirar; esta app borrará su sesión local ahora.")
        }
        .accessibilityIdentifier("loginScreen")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ACCESO SEGURO")
                .font(.system(size: eyebrowFontSize, weight: .bold, design: .rounded))
                .tracking(1.6)
                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
            Text("Bienvenido de nuevo")
                .font(.system(size: headingFontSize, weight: .bold, design: .rounded))
                .tracking(-0.5)
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Ingresa a tu espacio académico para continuar.")
                .font(.body)
                .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let user = viewModel.authenticatedUser {
                authenticatedSession(user)
            } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Correo electrónico")
                    .font(.system(size: fieldLabelFontSize, weight: .semibold))
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                HStack(spacing: 12) {
                    Image(systemName: "envelope")
                        .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                        .accessibilityHidden(true)
                    TextField(
                        "Correo electrónico",
                        text: $viewModel.email,
                        prompt: Text("nombre@colegio.edu.co").foregroundColor(LuminoColors.placeholderText(for: colorScheme))
                    )
                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: .email)
                        .accessibilityIdentifier("loginEmailField")
                        .onSubmit { focusedField = .password }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1))
                if let emailError = viewModel.emailError {
                    fieldError(emailError, identifier: "emailError")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Contraseña")
                    .font(.system(size: fieldLabelFontSize, weight: .semibold))
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                HStack(spacing: 12) {
                    Image(systemName: "lock")
                        .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                        .accessibilityHidden(true)
                    Group {
                        if viewModel.isPasswordVisible {
                            TextField(
                                "Contraseña",
                                text: $viewModel.password,
                                prompt: Text("Escribe tu contraseña").foregroundColor(LuminoColors.placeholderText(for: colorScheme))
                            )
                                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        } else {
                            SecureField(
                                "Contraseña",
                                text: $viewModel.password,
                                prompt: Text("Escribe tu contraseña").foregroundColor(LuminoColors.placeholderText(for: colorScheme))
                            )
                                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                        }
                    }
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focusedField, equals: .password)
                    .accessibilityIdentifier("loginPasswordField")
                    .onSubmit { Task { await viewModel.submit() } }

                    Button {
                        viewModel.isPasswordVisible.toggle()
                    } label: {
                        Image(systemName: viewModel.isPasswordVisible ? "eye.slash" : "eye")
                            .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(viewModel.isPasswordVisible ? "Ocultar contraseña" : "Mostrar contraseña")
                    .accessibilityIdentifier("togglePasswordVisibility")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .frame(minHeight: 52)
                .background(LuminoColors.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(LuminoColors.controlBorder(for: colorScheme), lineWidth: 1))
                if let passwordError = viewModel.passwordError {
                    fieldError(passwordError, identifier: "passwordError")
                }
            }
            }

            if viewModel.requiresInternetConnection {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Necesitas conexión a internet")
                        .font(.headline)
                        .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                    Text("Para proteger tu información académica, necesitamos verificar nuevamente tu acceso")
                        .font(.footnote)
                        .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Reintentar conexión") {
                        Task { await viewModel.retrySessionValidation() }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("sessionValidationRetryButton")
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LuminoColors.canvas(for: colorScheme), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("sessionValidationRequired")
            }

            if let message = viewModel.statusMessage {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: viewModel.statusIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    Text(LocalizedStringKey(message)).fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
                .foregroundStyle(viewModel.statusIsError ? LuminoColors.dangerText : LuminoColors.corporateStrong)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(viewModel.statusIsError ? LuminoColors.dangerSurface : Color(hexValue: 0xEAF2FF), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("loginStatusMessage")
            }

            if viewModel.authenticatedUser == nil {
                Button {
                    focusedField = nil
                    Task { await viewModel.submit() }
                } label: {
                    HStack(spacing: 10) {
                        if viewModel.isSubmitting { ProgressView().tint(.white) }
                        Text(viewModel.isSubmitting ? "Validando…" : "Iniciar sesión")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(.white)
                    .background(LuminoColors.corporate, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isSubmitting)
                .accessibilityIdentifier("loginSubmitButton")

                Button("¿Olvidaste tu contraseña?") {
                    isRecoveryNoticePresented = true
                }
                .font(.system(size: interactiveFontSize, weight: .semibold))
                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("passwordRecoveryNoticeButton")
            } else {
                Button("Cerrar sesión") {
                    Task { await viewModel.logout() }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(viewModel.isSubmitting)
                .accessibilityIdentifier("logoutButton")

                Button("Cerrar todas las sesiones") {
                    isLogoutAllConfirmationPresented = true
                }
                .font(.system(size: interactiveFontSize, weight: .semibold))
                .foregroundStyle(LuminoColors.interactiveText(for: colorScheme))
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(viewModel.isSubmitting)
                .accessibilityIdentifier("logoutAllButton")
            }
        }
    }

    private func authenticatedSession(_ user: AuthenticatedUserSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sesión móvil activa")
                .font(.system(size: sessionTitleFontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(LuminoColors.primaryText(for: colorScheme))
                .accessibilityAddTraits(.isHeader)
            Text("\(user.profile.firstName) \(user.profile.lastName)")
                .font(.body)
                .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
            Text(user.profile.email)
                .font(.footnote)
                .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
            Text("La navegación por institución y perfil estará disponible en MOB.1.3.")
                .font(.footnote)
                .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(LuminoColors.canvas(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("authenticatedSessionPanel")
    }

    private func fieldError(_ message: String, identifier: String) -> some View {
        Text(LocalizedStringKey(message))
            .font(.footnote)
            .foregroundStyle(LuminoColors.dangerText)
            .accessibilityIdentifier(identifier)
    }
}

private extension Color {
    init(hexValue: UInt32) {
        self.init(
            .sRGB,
            red: Double((hexValue >> 16) & 0xFF) / 255,
            green: Double((hexValue >> 8) & 0xFF) / 255,
            blue: Double(hexValue & 0xFF) / 255,
            opacity: 1
        )
    }
}

#Preview {
    LoginView(viewModel: LoginViewModel(repository: UnconfiguredAuthenticationRepository()))
}
