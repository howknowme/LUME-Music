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

// English and Romanian need their own word for one.
func songCount(_ n: Int) -> String { n == 1 ? L("1 song") : Lf("%d songs", n) }
func playCount(_ n: Int) -> String { n == 1 ? L("1 play") : Lf("%d plays", n) }
func dayCount(_ n: Int) -> String { n == 1 ? L("1 day") : Lf("%d days", n) }
