import Foundation
import LumeCore
import Observation

enum AppearanceMode: String, CaseIterable { case system, light, dark }
enum PlayerStyle: String, CaseIterable { case classic, immersive, visualizer }
enum AppLanguage: String, CaseIterable {
    case system, en, ru, ro
    var title: String {
        switch self {
        case .system: return L("System")
        case .en: return "English"
        case .ru: return "Русский"
        case .ro: return "Română"
        }
    }
}

/// Every user preference, persisted on change.
@MainActor @Observable
final class AppSettings {
    private let defaults: UserDefaults

    var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var accent: String { didSet { defaults.set(accent, forKey: "accent") } }
    var effectIntensity: Double { didSet { defaults.set(effectIntensity, forKey: "effectIntensity") } }
    var playerStyle: PlayerStyle { didSet { defaults.set(playerStyle.rawValue, forKey: "playerStyle") } }
    var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: "language")
            Localizer.use(language)
        }
    }
    var crossfade: Double { didSet { defaults.set(crossfade, forKey: "crossfade") } }
    var gapless: Bool { didSet { defaults.set(gapless, forKey: "gapless") } }
    var normalize: Bool { didSet { defaults.set(normalize, forKey: "normalize") } }
    var playbackRate: Double { didSet { defaults.set(playbackRate, forKey: "playbackRate") } }
    var eqEnabled: Bool { didSet { defaults.set(eqEnabled, forKey: "eqEnabled") } }
    var eqGains: [Float] { didSet { defaults.set(eqGains.map(Double.init), forKey: "eqGains") } }
    var eqPreamp: Float { didSet { defaults.set(Double(eqPreamp), forKey: "eqPreamp") } }
    var eqAutoHeadroom: Bool { didSet { defaults.set(eqAutoHeadroom, forKey: "eqAutoHeadroom") } }
    var eqPresetName: String { didSet { defaults.set(eqPresetName, forKey: "eqPresetName") } }
    var customPresets: [EQPreset] { didSet { defaults.set(try? JSONEncoder().encode(customPresets), forKey: "customPresets") } }
    var collectStatistics: Bool { didSet { defaults.set(collectStatistics, forKey: "collectStatistics") } }
    var lyricsFontSize: Double { didSet { defaults.set(lyricsFontSize, forKey: "lyricsFontSize") } }
    var searchHistory: [String] { didSet { defaults.set(searchHistory, forKey: "searchHistory") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .dark
        accent = defaults.string(forKey: "accent") ?? "A78BFA"
        effectIntensity = defaults.object(forKey: "effectIntensity") as? Double ?? 1
        playerStyle = PlayerStyle(rawValue: defaults.string(forKey: "playerStyle") ?? "") ?? .classic
        language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        crossfade = defaults.double(forKey: "crossfade")
        gapless = defaults.object(forKey: "gapless") as? Bool ?? true
        normalize = defaults.object(forKey: "normalize") as? Bool ?? true
        playbackRate = defaults.object(forKey: "playbackRate") as? Double ?? 1
        eqEnabled = defaults.bool(forKey: "eqEnabled")
        eqGains = Equalizer.clamp((defaults.array(forKey: "eqGains") as? [Double] ?? []).map(Float.init))
        eqPreamp = Float(defaults.double(forKey: "eqPreamp"))
        eqAutoHeadroom = defaults.object(forKey: "eqAutoHeadroom") as? Bool ?? true
        eqPresetName = defaults.string(forKey: "eqPresetName") ?? "Flat"
        customPresets = defaults.data(forKey: "customPresets").flatMap { try? JSONDecoder().decode([EQPreset].self, from: $0) } ?? []
        collectStatistics = defaults.object(forKey: "collectStatistics") as? Bool ?? true
        lyricsFontSize = defaults.object(forKey: "lyricsFontSize") as? Double ?? 26
        searchHistory = defaults.stringArray(forKey: "searchHistory") ?? []
        Localizer.use(language)
    }

    func remember(search: String) {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard query.count > 1 else { return }
        searchHistory = Array(([query] + searchHistory.filter { $0.caseInsensitiveCompare(query) != .orderedSame }).prefix(12))
    }
}
