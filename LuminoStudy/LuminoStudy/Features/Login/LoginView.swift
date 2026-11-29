import SwiftUI

struct LoginView: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: LoginViewModel
    @State private var isRecoveryNoticePresented = false
    @FocusState private var focusedField: Field?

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
            Text("La recuperación estará disponible cuando se integre el servicio de autenticación.")
        }
        .accessibilityIdentifier("loginScreen")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ACCESO SEGURO")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .tracking(1.6)
                .foregroundStyle(LuminoColors.corporate)
            Text("Bienvenido de nuevo")
                .font(.system(size: 30, weight: .bold, design: .rounded))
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
            VStack(alignment: .leading, spacing: 8) {
                Text("Correo electrónico")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                HStack(spacing: 12) {
                    Image(systemName: "envelope")
                        .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                        .accessibilityHidden(true)
                    TextField("nombre@colegio.edu.co", text: $viewModel.email)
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
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LuminoColors.secondaryText(for: colorScheme))
                HStack(spacing: 12) {
                    Image(systemName: "lock")
                        .foregroundStyle(LuminoColors.mutedText(for: colorScheme))
                        .accessibilityHidden(true)
                    Group {
                        if viewModel.isPasswordVisible {
                            TextField("Escribe tu contraseña", text: $viewModel.password)
                        } else {
                            SecureField("Escribe tu contraseña", text: $viewModel.password)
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

            if let message = viewModel.statusMessage {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: viewModel.statusIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    Text(message).fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
                .foregroundStyle(viewModel.statusIsError ? LuminoColors.dangerText : LuminoColors.corporateStrong)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(viewModel.statusIsError ? LuminoColors.dangerSurface : Color(hexValue: 0xEAF2FF), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("loginStatusMessage")
            }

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
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(LuminoColors.academicInteraction)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityIdentifier("passwordRecoveryNoticeButton")
        }
    }

    private func fieldError(_ message: String, identifier: String) -> some View {
        Text(message)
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
    LoginView(viewModel: LoginViewModel(repository: MockLoginRepository()))
}
