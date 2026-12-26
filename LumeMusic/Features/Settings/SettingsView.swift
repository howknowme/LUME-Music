import LumeCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            ThemedForm {
                NavigationLink { AppearanceSettings() } label: { Label(L("Appearance"), systemImage: "paintbrush") }
                NavigationLink { AudioSettings() } label: { Label(L("Audio"), systemImage: "speaker.wave.2") }
                NavigationLink { LibrarySettings() } label: { Label(L("Library"), systemImage: "square.stack") }
                NavigationLink { StorageSettings() } label: { Label(L("Storage"), systemImage: "internaldrive") }
                Picker(selection: $settings.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Label(L("Language"), systemImage: "globe")
                }
                NavigationLink { PrivacySettings() } label: { Label(L("Privacy"), systemImage: "hand.raised") }
                Section {
                    LabeledContent(L("Version"), value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                } footer: {
                    Text(L("LUME Music works entirely on this iPhone. No ads, accounts or tracking."))
                }
            }
            .screenBackground()
            .navigationTitle(L("Settings"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .tint(Color(hex: settings.accent))
        .preferredColorScheme(settings.appearance == .system ? nil : (settings.appearance == .dark ? .dark : .light))
    }
}

private struct AppearanceSettings: View {
    @Environment(AppSettings.self) private var settings
    @State private var icon = UIApplication.shared.alternateIconName

    var body: some View {
        @Bindable var settings = settings
        ThemedForm {
            Section(L("Theme")) {
                Picker(L("Theme"), selection: $settings.appearance) {
                    Text(L("System")).tag(AppearanceMode.system)
                    Text(L("Light")).tag(AppearanceMode.light)
                    Text(L("Dark")).tag(AppearanceMode.dark)
                }
                .pickerStyle(.segmented)
            }
            Section(L("Accent Color")) {
                HStack {
                    ForEach(Theme.accentChoices, id: \.self) { hex in
                        Button { settings.accent = hex } label: {
                            Circle().fill(Color(hex: hex)).frame(width: 34, height: 34)
                                .overlay { if settings.accent == hex { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black) } }
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("#\(hex)")
                    }
                }
            }
            Section(L("Background Effect Intensity")) {
                Slider(value: $settings.effectIntensity, in: 0...1)
            }
            Section(L("Now Playing Style")) {
                Picker(L("Now Playing Style"), selection: $settings.playerStyle) {
                    Text(L("Classic")).tag(PlayerStyle.classic)
                    Text(L("Immersive")).tag(PlayerStyle.immersive)
                    Text(L("Visualizer")).tag(PlayerStyle.visualizer)
                }
                .pickerStyle(.segmented)
            }
            Section(L("App Icon")) {
                iconRow(L("Default"), nil)
                iconRow(L("Light"), "AppIconLight")
                iconRow(L("Mono"), "AppIconMono")
            }
        }
        .screenBackground()
        .navigationTitle(L("Appearance"))
    }

    private func iconRow(_ title: String, _ name: String?) -> some View {
        Button {
            UIApplication.shared.setAlternateIconName(name) { error in
                Task { @MainActor in if error == nil { icon = name } }
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if icon == name { Image(systemName: "checkmark") }
            }
        }
    }
}

private struct AudioSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerController.self) private var player
    @State private var equalizer = false

    var body: some View {
        @Bindable var settings = settings
        ThemedForm {
            Button(L("Equalizer"), systemImage: "slider.vertical.3") { equalizer = true }
            Section {
                LabeledContent(L("Crossfade"), value: settings.crossfade == 0 ? L("Off") : Lf("%d s", Int(settings.crossfade)))
                Slider(value: $settings.crossfade, in: 0...12, step: 1)
                Toggle(L("Gapless Playback"), isOn: $settings.gapless)
                Toggle(L("Volume Normalization"), isOn: $settings.normalize)
            } footer: {
                Text(L("Crossfade mixes the end of a track with the start of the next. Normalization uses ReplayGain tags, or an estimate."))
            }
            Picker(L("Playback Speed"), selection: $settings.playbackRate) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
            SleepTimerMenu()
            if let remaining = player.sleepRemaining { LabeledContent(L("Sleep Timer"), value: TimeText.format(remaining)) }
        }
        .screenBackground()
        .navigationTitle(L("Audio"))
        .sheet(isPresented: $equalizer) { EqualizerView() }
        .onChange(of: settings.crossfade) { player.applyAudioSettings() }
        .onChange(of: settings.gapless) { player.applyAudioSettings() }
        .onChange(of: settings.playbackRate) { player.applyAudioSettings() }
    }
}

private struct LibrarySettings: View {
    @Environment(LibraryStore.self) private var library
    @Environment(Importer.self) private var importer
    @State private var importing = false
    @State private var transfer = false
    @State private var restoring = false
    @State private var downloading = false
    @State private var link = ""
    @State private var shared: URL?
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        ThemedForm {
            Section(L("Add Music")) {
                Button(L("Import from Files"), systemImage: "folder") { importing = true }
                Button(L("Wi-Fi Transfer"), systemImage: "wifi") { transfer = true }
                Button(L("Download from Link"), systemImage: "link") { downloading = true }
            }
            Section(L("Maintenance")) {
                NavigationLink { DuplicatesView() } label: { Label(L("Find Duplicates"), systemImage: "doc.on.doc") }
                Button(L("Rescan Audio Info"), systemImage: "arrow.clockwise") { Task { await rescan() } }.disabled(busy)
                Button(L("Remove Unused Covers"), systemImage: "photo.on.rectangle.angled") { cleanCovers() }
            }
            Section {
                Button(L("Export Backup"), systemImage: "square.and.arrow.up") { shared = library.makeBackup() }
                Button(L("Restore Backup"), systemImage: "square.and.arrow.down") { restoring = true }
            } header: {
                Text(L("Backup"))
            } footer: {
                Text(L("The backup holds playlists, favorites, edits and play counts. It does not contain the audio files."))
            }
            if busy { ProgressView() }
        }
        .screenBackground()
        .navigationTitle(L("Library"))
        .fileImporter(isPresented: $importing, allowedContentTypes: UTType.lumeImportable, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { importer.start(urls) }
        }
        .background {
            Color.clear.fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { message = Lf("Restored %d songs", library.restore(from: data)) }
            }
        }
        .sheet(isPresented: $transfer) { TransferView() }
        .sheet(item: $shared) { ShareSheet(url: $0) }
        .alert(L("Download from Link"), isPresented: $downloading) {
            TextField("https://…", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
            Button(L("Download")) { Task { await download() } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("A direct link to an audio file or ZIP that you have the right to download."))
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        }
    }

    private func download() async {
        busy = true
        defer { busy = false }
        do {
            importer.start([try await LinkDownloader.download(link)])
            link = ""
            await importer.wait()
            message = Lf("Added %d songs", importer.added)
        } catch {
            message = L("Download failed. Use a direct https link to an audio file.")
        }
    }

    private func rescan() async {
        busy = true
        defer { busy = false }
        var missing = 0
        for track in library.tracks {
            guard FileManager.default.fileExists(atPath: track.url.path),
                  let m = try? await MetadataReader.read(url: track.url, format: track.audioFormat, fileSize: track.fileSize) else {
                missing += 1
                continue
            }
            // Technical values only; your edits to names stay.
            track.duration = m.duration
            track.bitrate = m.bitrate
            track.sampleRate = m.sampleRate
            track.bitDepth = m.bitDepth
            track.channels = m.channels
            if track.artworkID == nil, let data = m.artwork { track.artworkID = ArtworkStore.save(data) }
        }
        library.commit()
        message = Lf("Rescan finished. Unreadable files: %d", missing)
    }

    private func cleanCovers() {
        var used = Set(library.tracks.compactMap(\.artworkID))
        used.formUnion(library.playlists.compactMap(\.artworkID))
        let files = (try? FileManager.default.contentsOfDirectory(at: Storage.artwork, includingPropertiesForKeys: nil)) ?? []
        var removed = 0
        for file in files where !used.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
            removed += 1
        }
        message = Lf("Removed %d covers", removed)
    }
}

/// Same title, artist and length, even when the files differ.
private struct DuplicatesView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(UIState.self) private var ui
    @State private var deleting: Track?

    var body: some View {
        let groups = Dictionary(grouping: library.tracks) {
            "\(TextFolding.fold($0.title))|\(TextFolding.fold($0.artist))|\(Int($0.duration.rounded()))"
        }.filter { $0.value.count > 1 }
        List {
            ForEach(groups.keys.sorted(), id: \.self) { key in
                Section {
                    ForEach(groups[key] ?? []) { track in
                        VStack(alignment: .leading) {
                            TrackRow(track: track)
                            Text(track.qualityDescription).font(.caption2).foregroundStyle(.secondary)
                        }
                        .swipeActions { Button(L("Delete"), role: .destructive) { deleting = track } }
                    }
                }
            }
        }
        .overlay { if groups.isEmpty { ContentUnavailableView(L("No Duplicates"), systemImage: "checkmark.circle") } }
        .screenBackground()
        .navigationTitle(L("Find Duplicates"))
        .confirmationDialog(L("Delete from Library"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive) {
                if let deleting { library.delete([deleting.id]) }
                deleting = nil
            }
        }
    }
}

private struct StorageSettings: View {
    @State private var music: Int64 = 0
    @State private var covers: Int64 = 0
    @State private var cache: Int64 = 0
    @State private var free: Int64 = 0

    var body: some View {
        ThemedForm {
            LabeledContent(L("Music"), value: Storage.format(music))
            LabeledContent(L("Covers"), value: Storage.format(covers))
            LabeledContent(L("Cache"), value: Storage.format(cache))
            LabeledContent(L("Free Space"), value: Storage.format(free))
            Section {
                Button(L("Clear Cache")) {
                    Storage.clearCache()
                    Task { await measure() }
                }
            } footer: {
                Text(L("Only converted audio and thumbnails are removed. Your music is kept."))
            }
        }
        .screenBackground()
        .navigationTitle(L("Storage"))
        .task { await measure() }
    }

    private func measure() async {
        let sizes = await Task.detached {
            (Storage.size(of: Storage.music), Storage.size(of: Storage.artwork), Storage.size(of: Storage.caches), Storage.freeSpace)
        }.value
        (music, covers, cache, free) = sizes
    }
}

private struct PrivacySettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @State private var confirming = false

    var body: some View {
        @Bindable var settings = settings
        ThemedForm {
            Section {
                Toggle(L("Collect Listening Statistics"), isOn: $settings.collectStatistics)
            } footer: {
                Text(L("Statistics stay on this iPhone and are never sent anywhere."))
            }
            Button(L("Clear History and Statistics"), role: .destructive) { confirming = true }
            Button(L("Clear Search History")) { settings.searchHistory = [] }
        }
        .screenBackground()
        .navigationTitle(L("Privacy"))
        .confirmationDialog(L("Clear History and Statistics"), isPresented: $confirming, titleVisibility: .visible) {
            Button(L("Clear"), role: .destructive) { library.clearHistory() }
        }
    }
}

/// A form whose cards share the app's violet surface.
private struct ThemedForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Group { content }.listRowBackground(Theme.surface.opacity(0.75))
        }
    }
}
