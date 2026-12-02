import Testing
@testable import LuminoStudy

struct LoginFlowTests {
    @MainActor
    @Test func validatesEmailAndRequiredPassword() {
        #expect(LoginInputValidation.emailError(for: "student@example.edu") == nil)
        #expect(LoginInputValidation.emailError(for: "not-an-email") != nil)
        #expect(LoginInputValidation.passwordError(for: "") == "Escribe tu contraseña.")
        #expect(LoginInputValidation.passwordError(for: "synthetic-pass") == nil)
    }

    @MainActor
    @Test func validatesOpenAPIPasswordMinimumLength() {
        #expect(LoginInputValidation.passwordError(for: String(repeating: "x", count: 11)) != nil)
        #expect(LoginInputValidation.passwordError(for: String(repeating: "x", count: 12)) == nil)
        #expect(MobileRole.allCases.map(\.rawValue) == ["STUDENT", "GUARDIAN", "TEACHER"])
    }

    @MainActor
    @Test func resolvesSupportedLanguageForFutureSettingsPreference() {
        #expect(AppLanguage.resolve(preference: "es", preferredLanguages: ["en-US"]) == .spanish)
        #expect(AppLanguage.resolve(preference: nil, preferredLanguages: ["en-US", "es-CO"]) == .english)
        #expect(AppLanguage.resolve(preference: nil, preferredLanguages: ["fr-FR", "es-CO"]) == .spanish)
        #expect(AppLanguage.resolve(preference: nil, preferredLanguages: ["fr-FR"]) == .spanish)
    }

    @MainActor
    @Test func detectsDeviceLanguageUntilSettingsIsAvailable() {
        #expect(AppLanguage.detect(preferredLanguages: ["en-US", "es-CO"]) == .english)
        #expect(AppLanguage.detect(preferredLanguages: ["es-CO", "en-US"]) == .spanish)
        #expect(AppLanguage.detect(preferredLanguages: ["fr-FR"]) == .spanish)
    }
}
