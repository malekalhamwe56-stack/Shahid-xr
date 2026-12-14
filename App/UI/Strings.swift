import ShahidCore

/// Text in the app's language. Both versions sit next to each other so neither is forgotten.
func tr(_ english: String, _ arabic: String) -> String {
    AppState.isArabic ? arabic : english
}

extension EnvironmentSpec {
    var localizedName: String { tr(english, arabic) }
}

extension ProcessingProfile {
    var localizedName: String { tr(english, arabic) }
}
