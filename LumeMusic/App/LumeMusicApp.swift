import SwiftUI

@main
struct LumeMusicApp: App {
    private let environment = AppEnvironment.shared

    init() { Theme.useExpandedTitles() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment.settings)
                .environment(environment.library)
                .environment(environment.importer)
                .environment(environment.player)
                .environment(environment.transfer)
                .environment(environment.ui)
                .onOpenURL { environment.open($0) }
        }
    }
}
