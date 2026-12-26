import AppIntents
import SwiftUI
import UIKit
import WidgetKit

private let accent = Color(red: 0.55, green: 0.36, blue: 0.96)

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// The app reloads timelines whenever playback or the library changes.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: WidgetSnapshot()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: WidgetStore.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now, snapshot: WidgetStore.load())], policy: .never))
    }
}

private struct Cover: View {
    let item: WidgetSnapshot.Item?

    var body: some View {
        Group {
            if let name = item?.artwork, let url = WidgetStore.artworkURL(name), let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [accent, Color(red: 0.51, green: 0.09, blue: 0.26)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "waveform").font(.title2.weight(.semibold)).foregroundStyle(.white)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct Controls: View {
    let playing: Bool

    var body: some View {
        HStack(spacing: 18) {
            Button(intent: PreviousTrackIntent()) { Image(systemName: "backward.fill") }
            Button(intent: TogglePlaybackIntent()) { Image(systemName: playing ? "pause.fill" : "play.fill").font(.title2) }
            Button(intent: NextTrackIntent()) { Image(systemName: "forward.fill") }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

struct NowPlayingWidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let s = entry.snapshot
        switch family {
        case .accessoryInline:
            Label(s.current?.title ?? "LUME", systemImage: "music.note")
        case .accessoryCircular:
            Button(intent: TogglePlaybackIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: s.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                }
            }
            .buttonStyle(.plain)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(s.current?.title ?? "LUME Music").font(.headline).lineLimit(1)
                Text(s.current?.artist ?? "").font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Cover(item: s.current).frame(width: 56)
                    Spacer()
                    Button(intent: TogglePlaybackIntent()) {
                        Image(systemName: s.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.largeTitle)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Text(s.current?.title ?? "LUME").font(.headline).lineLimit(1)
                Text(s.current?.artist ?? "").font(.caption).opacity(0.7).lineLimit(1)
            }
            .foregroundStyle(.white)
        case .systemMedium:
            player(s)
        default:
            VStack(alignment: .leading, spacing: 14) {
                player(s)
                Divider().overlay(.white.opacity(0.2))
                ForEach(s.recent.prefix(3), id: \.self) { item in
                    HStack(spacing: 10) {
                        Cover(item: item).frame(width: 36)
                        VStack(alignment: .leading) {
                            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(item.artist).font(.caption).opacity(0.65).lineLimit(1)
                        }
                        Spacer()
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
        }
    }

    private func player(_ s: WidgetSnapshot) -> some View {
        HStack(spacing: 14) {
            Cover(item: s.current).frame(maxHeight: 120)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.current?.title ?? "LUME Music").font(.headline).lineLimit(1)
                Text(s.current?.artist ?? "").font(.subheadline).opacity(0.7).lineLimit(1)
                Spacer(minLength: 0)
                Controls(playing: s.isPlaying)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }
}

private var widgetBackground: some View {
    LinearGradient(colors: [Color(red: 0.16, green: 0.11, blue: 0.3), Color(red: 0.03, green: 0.03, blue: 0.04)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NowPlaying", provider: Provider()) { entry in
            NowPlayingWidgetView(entry: entry)
                .containerBackground(for: .widget) { widgetBackground }
                .widgetURL(URL(string: "lume://player"))
        }
        .configurationDisplayName("Now Playing")
        .description("The current track with playback controls.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct FavoritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Favorites", provider: Provider()) { entry in
            Button(intent: PlayFavoritesIntent()) {
                VStack(alignment: .leading) {
                    Image(systemName: "heart.fill").font(.largeTitle).foregroundStyle(accent)
                    Spacer()
                    Text("Favorites").font(.headline)
                    Text("\(entry.snapshot.favoriteCount)").font(.caption).opacity(0.7)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .containerBackground(for: .widget) { widgetBackground }
        }
        .configurationDisplayName("Favorites")
        .description("Shuffle your favorite songs.")
        .supportedFamilies([.systemSmall])
    }
}

struct PlaylistWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Playlist"
    @Parameter(title: "Playlist") var playlist: PlaylistEntity?
}

struct PlaylistEntry: TimelineEntry {
    let date: Date
    let playlist: PlaylistEntity?
}

struct PlaylistProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PlaylistEntry { PlaylistEntry(date: .now, playlist: nil) }
    func snapshot(for configuration: PlaylistWidgetConfiguration, in context: Context) async -> PlaylistEntry {
        PlaylistEntry(date: .now, playlist: configuration.playlist)
    }
    func timeline(for configuration: PlaylistWidgetConfiguration, in context: Context) async -> Timeline<PlaylistEntry> {
        Timeline(entries: [PlaylistEntry(date: .now, playlist: configuration.playlist)], policy: .never)
    }
}

struct PlaylistWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Playlist", intent: PlaylistWidgetConfiguration.self, provider: PlaylistProvider()) { entry in
            Group {
                if let playlist = entry.playlist {
                    Button(intent: PlayPlaylistIntent(playlist: playlist)) { label(playlist.name, "play.fill") }.buttonStyle(.plain)
                } else {
                    label("Choose a playlist", "music.note.list")
                }
            }
            .containerBackground(for: .widget) { widgetBackground }
        }
        .configurationDisplayName("Playlist")
        .description("Start a playlist with one tap.")
        .supportedFamilies([.systemSmall])
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(accent)
            Spacer()
            Text(title).font(.headline).lineLimit(2)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@main
struct LumeWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        FavoritesWidget()
        PlaylistWidget()
    }
}
