import AppIntents

/// Siri and Shortcuts phrases.
struct LumeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShuffleLibraryIntent(), phrases: ["Shuffle \(.applicationName)", "Shuffle my music in \(.applicationName)"],
                    shortTitle: "Shuffle My Music", systemImageName: "shuffle")
        AppShortcut(intent: PlayFavoritesIntent(), phrases: ["Play my favorites in \(.applicationName)"],
                    shortTitle: "Play Favorites", systemImageName: "heart.fill")
        AppShortcut(intent: TogglePlaybackIntent(), phrases: ["Pause \(.applicationName)", "Resume \(.applicationName)"],
                    shortTitle: "Play or Pause", systemImageName: "playpause.fill")
        AppShortcut(intent: PlayPlaylistIntent(), phrases: ["Play a playlist in \(.applicationName)"],
                    shortTitle: "Play Playlist", systemImageName: "music.note.list")
    }
}
