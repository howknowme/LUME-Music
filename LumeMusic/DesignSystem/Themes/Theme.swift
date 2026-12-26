import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    init(rgb: SIMD3<Double>) { self.init(red: rgb.x, green: rgb.y, blue: rgb.z) }
}

extension EnvironmentValues {
    /// The colour chosen in Settings; set once at the root and inherited by sheets.
    @Entry var accent: Color = Color(hex: "8B6CFF")
}

/// The system's neutrals, one violet for what you can touch, a coral for what you love.
/// Colour otherwise comes from the covers.
enum Theme {
    static let surface = Color(uiColor: .secondarySystemBackground)
    static let secondaryText = Color.secondary
    static let love = Color(hex: "FF5C8A")
    static let accentChoices = ["8B6CFF", "5E5CE6", "BF5AF2", "FF5C8A", "FF9F0A", "40C8E0"]
    static let cardRadius: CGFloat = 16
    static let artworkRadius: CGFloat = 10

    /// Large titles use the expanded cut of SF Pro: the app's own voice without a custom font.
    @MainActor static func useExpandedTitles() {
        let font = UIFont.systemFont(ofSize: 31, weight: .bold, width: .expanded)
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: font)]
    }
}

extension Font {
    static func display(_ style: Font.TextStyle) -> Font { .system(style, design: .default, weight: .bold).width(.expanded) }
}

enum TimeText {
    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(max(seconds, 0).rounded(.down))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
