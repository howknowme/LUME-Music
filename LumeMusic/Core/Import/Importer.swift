import CryptoKit
import Foundation
import LumeCore
import Observation
import ZIPFoundation

struct ImportedFile: Sendable {
    let id: UUID
    let fileName: String
    let originalName: String
    let folder: String
    let format: AudioFormat
    let fileSize: Int
    let hash: String
    let artworkID: String?
    let metadata: AudioMetadata
}

enum ImportFailure: Error {
    case duplicate, unsupported, damaged, noSpace, copyFailed
    var message: String {
        switch self {
        case .duplicate: return L("Already in your library")
        case .unsupported: return L("Unsupported format")
        case .damaged: return L("File is damaged")
        case .noSpace: return L("Not enough free space")
        case .copyFailed: return L("Could not copy the file")
        }
    }
}

/// Off-main file work for one audio file.
enum ImportWorker {
    static func hash(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func process(_ source: URL, folder: String, known: Set<String>) async throws -> ImportedFile {
        guard let format = AudioFormat.sniff(fileAt: source) else {
            throw AudioFormat.supportedExtensions.contains(source.pathExtension.lowercased()) ? ImportFailure.damaged : ImportFailure.unsupported
        }
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard Storage.freeSpace - Int64(size) > 100 * 1024 * 1024 else { throw ImportFailure.noSpace }
        let digest: String
        do { digest = try hash(of: source) } catch { throw ImportFailure.copyFailed }
        if known.contains(digest) { throw ImportFailure.duplicate }

        let id = UUID()
        let fileName = id.uuidString + "." + format.preferredExtension
        let target = Storage.music.appendingPathComponent(fileName)
        do { try FileManager.default.copyItem(at: source, to: target) } catch { throw ImportFailure.copyFailed }
        do {
            var metadata = try await MetadataReader.read(url: target, format: format, fileSize: size)
            let original = source.lastPathComponent
            if metadata.title.isEmpty {
                // "Artist - Title.mp3" is the common untagged convention.
                let stem = (original as NSString).deletingPathExtension
                let parts = stem.components(separatedBy: " - ")
                if parts.count >= 2 && metadata.artist.isEmpty {
                    metadata.artist = parts[0]
                    metadata.title = parts.dropFirst().joined(separator: " - ")
                } else {
                    metadata.title = stem
                }
            }
            let artwork = metadata.artwork.flatMap(ArtworkStore.save)
            metadata.artwork = nil
            return ImportedFile(id: id, fileName: fileName, originalName: original, folder: folder, format: format,
                                fileSize: size, hash: digest, artworkID: artwork, metadata: metadata)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw ImportFailure.damaged
        }
    }
}

@MainActor @Observable
final class Importer {
    struct Failure: Identifiable {
        let id = UUID()
        let url: URL
        let folder: String
        let reason: ImportFailure
    }

    private(set) var isRunning = false
    private(set) var total = 0
    private(set) var completed = 0
    private(set) var added = 0
    private(set) var failures: [Failure] = []

    private let library: LibraryStore
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pendingBatches: [[URL]] = []

    init(library: LibraryStore) { self.library = library }

    func start(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pendingBatches.append(urls)
        guard !isRunning else { return }
        isRunning = true
        total = 0
        completed = 0
        added = 0
        failures = []
        task = Task { await drain() }
    }

    func cancel() {
        pendingBatches = []
        task?.cancel()
    }

    func retryFailed() {
        let urls = failures.filter { $0.reason != .duplicate }.map(\.url)
        start(urls)
    }

    /// Used by tests and Wi-Fi Transfer to await completion.
    func wait() async { await task?.value }

    private func drain() async {
        while !pendingBatches.isEmpty && !Task.isCancelled {
            await run(pendingBatches.removeFirst())
        }
        pendingBatches = []
        isRunning = false
    }

    private func run(_ urls: [URL]) async {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        var temporary: [URL] = []
        defer {
            scoped.forEach { $0.stopAccessingSecurityScopedResource() }
            temporary.forEach { try? FileManager.default.removeItem(at: $0) }
        }
        let (audio, sidecars, extracted) = await Task.detached(priority: .userInitiated) { Self.collect(urls) }.value
        temporary = extracted
        total += audio.count

        var known = library.contentHashes
        var batch: [ImportedFile] = []
        await withTaskGroup(of: (URL, String, Result<ImportedFile, ImportFailure>).self) { group in
            var next = 0
            func enqueue() {
                guard next < audio.count, !Task.isCancelled else { return }
                let (url, folder) = audio[next]
                let snapshot = known
                next += 1
                group.addTask {
                    do { return (url, folder, .success(try await ImportWorker.process(url, folder: folder, known: snapshot))) }
                    catch { return (url, folder, .failure(error as? ImportFailure ?? .damaged)) }
                }
            }
            for _ in 0..<3 { enqueue() }
            for await (url, folder, result) in group {
                completed += 1
                switch result {
                case .success(let file):
                    // Two identical files can be in flight at once.
                    if known.insert(file.hash).inserted {
                        Self.discardIfOwned(url)
                        batch.append(file)
                        added += 1
                    } else {
                        try? FileManager.default.removeItem(at: Storage.music.appendingPathComponent(file.fileName))
                        failures.append(Failure(url: url, folder: folder, reason: .duplicate))
                    }
                case .failure(let reason):
                    if reason == .duplicate { Self.discardIfOwned(url) }
                    failures.append(Failure(url: url, folder: folder, reason: reason))
                }
                if batch.count >= 40 {
                    insert(batch)
                    batch = []
                }
                enqueue()
            }
        }
        insert(batch)
        apply(sidecars)
        sidecars.forEach(Self.discardIfOwned)
    }

    /// Deletes copies the system or Wi-Fi Transfer made for us; never the user's originals.
    private static func discardIfOwned(_ url: URL) {
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Inbox")
        let path = url.standardizedFileURL.path
        let owned = [Storage.staging, inbox, FileManager.default.temporaryDirectory]
        if owned.contains(where: { path.hasPrefix($0.standardizedFileURL.path + "/") }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func insert(_ files: [ImportedFile]) {
        guard !files.isEmpty else { return }
        library.insert(files.map { f in
            let m = f.metadata
            let track = Track(id: f.id, title: m.title, artist: m.artist, album: m.album, genre: m.genre, year: m.year,
                              trackNumber: m.trackNumber, duration: m.duration, fileName: f.fileName, originalName: f.originalName,
                              folder: f.folder, format: f.format.rawValue, bitrate: m.bitrate, sampleRate: m.sampleRate,
                              bitDepth: m.bitDepth, channels: m.channels, fileSize: f.fileSize, contentHash: f.hash, artworkID: f.artworkID)
            track.lyrics = m.lyrics
            track.replayGainDB = m.replayGainDB
            track.replayPeak = m.replayPeak
            return track
        })
    }

    /// Lyrics files match tracks by file name; playlists are resolved after the audio.
    private func apply(_ sidecars: [URL]) {
        for url in sidecars {
            guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .windowsCP1251)) else { continue }
            let stem = url.deletingPathExtension().lastPathComponent.lowercased()
            if ["m3u", "m3u8"].contains(url.pathExtension.lowercased()) {
                library.importM3U(text: text, name: url.deletingPathExtension().lastPathComponent)
            } else if let track = library.tracks.first(where: { ($0.originalName as NSString).deletingPathExtension.lowercased() == stem }) {
                track.lyrics = text
                library.commit()
            }
        }
    }

    /// Expands folders and ZIP archives into audio files (with folder names) and sidecar files.
    nonisolated static func collect(_ urls: [URL]) -> (audio: [(URL, String)], sidecars: [URL], temporary: [URL]) {
        var collector = FileCollector()
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue { collector.walk(url, folder: url.lastPathComponent) } else { collector.add(url, folder: "") }
        }
        return (collector.audio, collector.sidecars, collector.temporary)
    }
}

private struct FileCollector {
    private static let extras = ["zip", "lrc", "txt", "m3u", "m3u8"]
    var audio: [(URL, String)] = []
    var sidecars: [URL] = []
    var temporary: [URL] = []

    mutating func add(_ url: URL, folder: String) {
        let ext = url.pathExtension.lowercased()
        if ext == "zip" {
            unpack(url, folder: folder)
        } else if Self.extras.contains(ext) {
            sidecars.append(url)
        } else {
            audio.append((url, folder))
        }
    }

    private mutating func unpack(_ url: URL, folder: String) {
        guard let archive = try? Archive(url: url, accessMode: .read) else {
            audio.append((url, folder))
            return
        }
        // Refuse archives that would not fit.
        let expanded = archive.reduce(Int64(0)) { $0 + Int64($1.uncompressedSize) }
        let target = Storage.staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
        // ZIPFoundation rejects entries that escape the destination.
        guard expanded < Storage.freeSpace / 2, (try? FileManager.default.unzipItem(at: url, to: target)) != nil else {
            audio.append((url, folder))
            return
        }
        temporary.append(target)
        walk(target, folder: url.deletingPathExtension().lastPathComponent)
    }

    mutating func walk(_ directory: URL, folder: String) {
        let items = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                                  options: [.skipsHiddenFiles])) ?? []
        for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                walk(item, folder: item.lastPathComponent)
            } else {
                let ext = item.pathExtension.lowercased()
                if AudioFormat.supportedExtensions.contains(ext) || Self.extras.contains(ext) { add(item, folder: folder) }
            }
        }
    }
}

/// Downloads a direct link to an audio file or archive chosen by the user.
enum LinkDownloader {
    static func download(_ link: String) async throws -> URL {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" else { throw ImportFailure.unsupported }
        let (temp, response) = try await URLSession.shared.download(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw ImportFailure.copyFailed }
        let name = PathSafety.safeFileName(response.suggestedFilename ?? url.lastPathComponent) ?? "download"
        let target = Storage.staging.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temp, to: target)
        return target
    }
}
