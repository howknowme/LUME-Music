import Foundation

/// In-app language switching: strings are looked up in the selected .lproj.
enum Localizer {
    nonisolated(unsafe) private(set) static var bundle = Bundle.main
    nonisolated(unsafe) private(set) static var locale = Locale.current

    static func use(_ language: AppLanguage) {
        if language != .system,
           let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
           let selected = Bundle(path: path) {
            bundle = selected
            locale = Locale(identifier: language.rawValue)
        } else {
            bundle = .main
            locale = .current
        }
    }
}

func L(_ key: String) -> String { Localizer.bundle.localizedString(forKey: key, value: key, table: nil) }
func Lf(_ key: String, _ args: CVarArg...) -> String { String(format: L(key), locale: Localizer.locale, arguments: args) }
