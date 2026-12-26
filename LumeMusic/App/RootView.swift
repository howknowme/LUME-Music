import SwiftUI
import UniformTypeIdentifiers

enum AppTab: String, Hashable { case home, search, library, playlists }

extension UTType {
    /// Everything the importer understands.
    static let lumeImportable: [UTType] = [.audio, .folder, .zip, .m3uPlaylist, .plainText]
        + ["flac", "ogg", "oga", "opus", "lrc", "m3u8", "caf", "m4a"].compactMap { UTType(filenameExtension: $0) }
}

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UIState.self) private var ui
    @Environment(Importer.self) private var importer
    @Environment(PlayerController.self) private var player
    @State private var tab: AppTab = .home
    @Namespace private var playerNamespace

    var body: some View {
        @Bindable var ui = ui
        TabView(selection: $tab) {
            Tab(L("Home"), systemImage: "house.fill", value: AppTab.home) { stack { HomeView() } }
            Tab(L("Search"), systemImage: "magnifyingglass", value: AppTab.search) { stack { SearchView() } }
            Tab(L("Library"), systemImage: "square.stack.fill", value: AppTab.library) { stack { LibraryView() } }
            Tab(L("Playlists"), systemImage: "music.note.list", value: AppTab.playlists) { stack { PlaylistsView() } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            MiniPlayer()
                .matchedTransitionSource(id: "player", in: playerNamespace)
        }
        .overlay(alignment: .top) { ImportBanner() }
        .fullScreenCover(isPresented: $ui.playerPresented) {
            NowPlayingView()
                .navigationTransition(.zoom(sourceID: "player", in: playerNamespace))
                .trackSheets(insidePlayer: true)
                .preferredColorScheme(.dark)
                .tint(Color(hex: settings.accent))
        }
        .fileImporter(isPresented: $ui.importerPresented, allowedContentTypes: UTType.lumeImportable, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { importer.start(urls) }
        }
        .trackSheets(insidePlayer: false)
        .tint(Color(hex: settings.accent))
        .preferredColorScheme(settings.appearance == .system ? nil : (settings.appearance == .dark ? .dark : .light))
        // Rebuild the hierarchy when the in-app language changes.
        .id(settings.language)
        // Outermost, so that sheets and the player inherit it.
        .environment(\.accent, Color(hex: settings.accent))
        .sensoryFeedback(.impact(weight: .light), trigger: player.isPlaying)
    }

    private func stack<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack {
            content()
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }
}
