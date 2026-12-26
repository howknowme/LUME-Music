import LumeCore
import Observation
import SwiftUI
import WidgetKit

/// Composition root: every service is created once and injected from here.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let settings: AppSettings
    let library: LibraryStore
    let importer: Importer
    let player: PlayerController
    let transfer: TransferServer
    let ui = UIState()

    private init() {
        let arguments = ProcessInfo.processInfo.arguments
        let testing = arguments.contains("-uiTesting")
        let defaults: UserDefaults
        if testing {
            defaults = UserDefaults(suiteName: "uiTesting")!
            defaults.removePersistentDomain(forName: "uiTesting")
        } else {
            defaults = .standard
        }
        settings = AppSettings(defaults: defaults)
        if let index = arguments.firstIndex(of: "-language"), arguments.indices.contains(index + 1),
           let language = AppLanguage(rawValue: arguments[index + 1]) {
            settings.language = language
        }
        library = LibraryStore(inMemory: testing)
        importer = Importer(library: library)
        player = PlayerController(library: library, settings: settings, defaults: defaults, silent: testing)
        transfer = TransferServer(importer: importer)
        player.onStateChange = { [weak self] in self?.updateWidgets() }
        IntentBridge.handler = { [weak self] command in await self?.handle(command) }
        #if DEBUG
        if arguments.contains("-demoLibrary") { DemoLibrary.seed(into: self) }
        #endif
        updateWidgets()
    }

    private var lastWidgetState = ""

    func updateWidgets() {
        let current = player.current
        // Widgets are reloaded only when something visible changed.
        let state = "\(current?.id.uuidString ?? "")-\(player.isPlaying)-\(library.revision)"
        guard state != lastWidgetState else { return }
        lastWidgetState = state
        func item(_ t: Track) -> WidgetSnapshot.Item {
            WidgetSnapshot.Item(id: t.id, title: t.title, artist: t.displayArtist, artwork: WidgetStore.copyArtwork(t.artworkID))
        }
        WidgetStore.save(WidgetSnapshot(
            current: current.map(item), isPlaying: player.isPlaying,
            recent: library.recentlyPlayed.prefix(4).map(item),
            favoriteCount: library.favorites.count,
            playlists: library.playlists.prefix(20).map { .init(id: $0.id, name: $0.name) }))
        WidgetCenter.shared.reloadAllTimelines()
    }

    func handle(_ command: PlayerCommand) async {
        switch command {
        case .toggle:
            if player.current == nil { player.play(library.tracks, shuffle: true) } else { player.toggle() }
        case .next: player.next()
        case .previous: player.previous()
        case .playFavorites: player.play(library.favorites, shuffle: true)
        case .shuffleAll: player.play(library.tracks, shuffle: true)
        case .playPlaylist(let id):
            if let playlist = library.playlists.first(where: { $0.id == id }) { player.play(library.tracks(playlist.trackIDs)) }
        }
        updateWidgets()
    }

    /// Files opened from Files, AirDrop or the share sheet; also widget deep links.
    func open(_ url: URL) {
        if url.scheme == "lume" {
            if url.host() == "player" && player.current != nil { ui.playerPresented = true }
            return
        }
        importer.start([url])
    }
}

/// Presentation state shared between screens.
@MainActor @Observable
final class UIState {
    var playerPresented = false
    var importerPresented = false
    var editingTrack: Track?
    var infoTrack: Track?
    var deletingIDs: [UUID] = []
    var newPlaylistIDs: [UUID]?
}
