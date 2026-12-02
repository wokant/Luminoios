import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable, Equatable {
    case spanish = "es"
    case english = "en"

    static let preferenceKey = "lumino_language_preference"

    var id: String { rawValue }

    var locale: Locale {
        Locale(identifier: self == .english ? "en_US" : "es")
    }

    static func resolve(preference: String?, preferredLanguages: [String]) -> AppLanguage {
        if let preference, let saved = AppLanguage(rawValue: preference) {
            return saved
        }

        for identifier in preferredLanguages {
            let languageCode = identifier.split(separator: "-").first.map(String.init)?.lowercased()
            if let languageCode, let language = AppLanguage(rawValue: languageCode) {
                return language
            }
        }

        return .spanish
    }

    /// Active until an in-app settings screen is available: follow the device language only.
    static func detect(preferredLanguages: [String]) -> AppLanguage {
        resolve(preference: nil, preferredLanguages: preferredLanguages)
    }

    var title: LocalizedStringKey {
        switch self {
        case .spanish: "Español"
        case .english: "English"
        }
    }
}

struct AppLanguagePicker: View {
    @AppStorage(AppLanguage.preferenceKey) private var preference = ""

    private var selectedLanguage: AppLanguage {
        AppLanguage.resolve(preference: preference, preferredLanguages: Locale.preferredLanguages)
    }

    var body: some View {
        Menu {
            ForEach(AppLanguage.allCases) { language in
                Button {
                    preference = language.rawValue
                } label: {
                    if language == selectedLanguage {
                        Label(language.title, systemImage: "checkmark")
                    } else {
                        Text(language.title)
                    }
                }
                .accessibilityIdentifier("languageOption-\(language.rawValue)")
            }
        } label: {
            Label(selectedLanguage.title, systemImage: "globe")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel("Idioma")
        .accessibilityHint("Selecciona el idioma de la aplicación.")
        .accessibilityIdentifier("languagePicker")
    }
}
