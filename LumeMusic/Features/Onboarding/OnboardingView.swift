import SwiftUI

/// Shown on Home while the library is empty.
struct OnboardingView: View {
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let importFiles: () -> Void
    let transfer: () -> Void
    @State private var progress = 0.0

    /// Intro, verse, chorus, break, chorus: the outline of a song.
    private static let song: [Float] = (0..<WaveformStore.count).map { i -> Float in
        let sections: [(end: Int, level: Float)] = [(8, 0.25), (24, 0.55), (40, 1), (50, 0.4), (66, 0.95)]
        let level: Float = sections.first { i < $0.end }?.level ?? 0.3
        let wobble: Float = abs(sin(Float(i) * 1.9) * cos(Float(i) * 0.7))
        return level * (0.55 + 0.45 * wobble)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            WaveformBars(peaks: Self.song, progress: progress, played: accent, rest: Color.primary.opacity(0.16))
                .frame(height: 130)
                .padding(.vertical, 28)
                .accessibilityHidden(true)
            Text(L("Your music. Always with you.")).font(.display(.largeTitle))
            Text(L("Add your own files once and listen without internet, ads or accounts."))
                .font(.body).foregroundStyle(Theme.secondaryText)
            VStack(spacing: 6) {
                Button(action: importFiles) {
                    Label(L("Import Music"), systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("importMusic")
                Button(action: transfer) {
                    Label(L("Transfer from Computer"), systemImage: "wifi").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
            }
            .font(.headline)
            .controlSize(.large)
            .padding(.top, 20)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if reduceMotion { progress = 0.55 }
            else { withAnimation(.easeOut(duration: 1.8).delay(0.2)) { progress = 0.55 } }
        }
    }
}
