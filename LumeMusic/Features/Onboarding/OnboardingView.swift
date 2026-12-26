import SwiftUI

/// Shown on Home while the library is empty.
struct OnboardingView: View {
    @Environment(\.accent) private var accent
    let importFiles: () -> Void
    let transfer: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 20) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 170, height: 170)
                .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
                .shadow(color: accent.opacity(0.5), radius: 40, y: 18)
                .phaseAnimator(reduceMotion ? [0] : [0, 1]) { view, phase in
                    view.offset(y: phase == 1 ? -8 : 0)
                } animation: { _ in .easeInOut(duration: 2.4) }
                .accessibilityHidden(true)
            Text(L("Your music. Always with you.")).font(.title2.bold()).multilineTextAlignment(.center)
            Text(L("Add your own files once and listen without internet, ads or accounts."))
                .font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
            GlassEffectContainer(spacing: 12) {
                VStack(spacing: 12) {
                    Button(action: importFiles) {
                        Label(L("Import Music"), systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.brand)
                    .accessibilityIdentifier("importMusic")
                    Button(action: transfer) {
                        Label(L("Transfer from Computer"), systemImage: "wifi").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                .font(.headline)
                .controlSize(.large)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 32)
        .padding(.top, 24)
        .frame(maxWidth: .infinity)
    }
}
