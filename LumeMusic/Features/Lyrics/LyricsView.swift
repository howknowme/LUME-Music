import LumeCore
import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var importing = false

    var body: some View {
        NavigationStack {
            Group {
                if let track = player.current, let raw = track.lyrics, !raw.isEmpty {
                    lines(Lyrics(parsing: raw))
                } else {
                    VStack(spacing: 16) {
                        ContentUnavailableView(L("No Lyrics"), systemImage: "quote.bubble",
                                               description: Text(L("Import an LRC or TXT file, or type the text yourself.")))
                        Button(L("Import File")) { importing = true }.buttonStyle(.brand)
                        Button(L("Write Lyrics")) { editing = true }.buttonStyle(.glass)
                    }
                    .padding(.bottom, 40)
                }
            }
            .screenBackground()
            .navigationTitle(player.current?.title ?? L("Lyrics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Close")) { dismiss() }.accessibilityIdentifier("closeSheet") }
                ToolbarItem(placement: .primaryAction) {
                    Menu(L("Options"), systemImage: "textformat.size") {
                        Button(L("Larger Text"), systemImage: "plus.magnifyingglass") { settings.lyricsFontSize = min(settings.lyricsFontSize + 3, 44) }
                        Button(L("Smaller Text"), systemImage: "minus.magnifyingglass") { settings.lyricsFontSize = max(settings.lyricsFontSize - 3, 16) }
                        Button(L("Edit Lyrics"), systemImage: "pencil") { editing = true }
                        Button(L("Import File"), systemImage: "doc") { importing = true }
                    }
                }
            }
            .sheet(isPresented: $editing) {
                if let track = player.current { LyricsEditor(track: track) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText] + [UTType(filenameExtension: "lrc")].compactMap { $0 }) { result in
                guard case .success(let url) = result, let track = player.current else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .windowsCP1251)) {
                    track.lyrics = text
                    library.commit()
                }
            }
        }
    }

    private func lines(_ lyrics: Lyrics) -> some View {
        let active = lyrics.isSynced ? lyrics.activeIndex(at: player.position + 0.2) : nil
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: settings.lyricsFontSize, weight: .bold))
                            .foregroundStyle(!lyrics.isSynced || index == active ? Color.primary : Color.secondary.opacity(0.55))
                            .scaleEffect(index == active ? 1.03 : 1, anchor: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let time = line.time { player.seek(to: time) }
                            }
                            .id(index)
                    }
                }
                .padding(24)
                .animation(.spring(duration: 0.4), value: active)
            }
            .onChange(of: active) { _, new in
                if let new { withAnimation(.spring(duration: 0.6)) { proxy.scrollTo(new, anchor: .center) } }
            }
            .onAppear { if let active { proxy.scrollTo(active, anchor: .center) } }
        }
    }
}

private struct LyricsEditor: View {
    let track: Track
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.body.monospaced())
                .padding()
                .navigationTitle(L("Edit Lyrics"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Save")) {
                            track.lyrics = text.isEmpty ? nil : text
                            library.commit()
                            dismiss()
                        }
                    }
                }
                .onAppear { text = track.lyrics ?? "" }
        }
    }
}
