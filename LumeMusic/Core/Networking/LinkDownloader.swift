import Foundation
import LumeCore

enum LinkError: Error {
    case invalid, closed(String), nothingFound, failed

    var message: String {
        switch self {
        case .invalid: return L("This does not look like a link.")
        case .closed(let service):
            return Lf("%@ does not allow apps to download its music. If you bought the track or its author offers a file, paste that link.", service)
        case .nothingFound: return L("No downloadable audio at this link.")
        case .failed: return L("Download failed. Check the link and your connection.")
        }
    }
}

/// Fetches what a pasted link offers. `LinkSource` decides which places are supported.
enum LinkDownloader {
    enum Result {
        /// The link was a file itself; it is already on disk.
        case file(URL)
        /// The link lists files to choose from.
        case list([RemoteFile])
    }

    static func open(_ link: String) async throws -> Result {
        switch LinkSource.classify(link) {
        case .invalid:
            throw LinkError.invalid
        case .closed(let service):
            throw LinkError.closed(service)
        case .archive(let item):
            guard let url = URL(string: "https://archive.org/metadata/" + item) else { throw LinkError.invalid }
            return try list(LinkParser.archiveFiles(metadata: try await data(url), item: item))
        case .yandexDisk(let shared):
            var api = URLComponents(string: "https://cloud-api.yandex.net/v1/disk/public/resources")!
            api.queryItems = [URLQueryItem(name: "public_key", value: shared.absoluteString), URLQueryItem(name: "limit", value: "500")]
            return try list(LinkParser.yandexFiles(try await data(api.url!)))
        case .web(let url):
            let (temporary, response) = try await URLSession.shared.download(from: url)
            try check(response)
            let type = response.mimeType?.lowercased() ?? ""
            if ["html", "xml", "rss"].contains(where: type.contains) {
                defer { try? FileManager.default.removeItem(at: temporary) }
                // Pages and feeds are small; anything larger is not one.
                let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size < 10 * 1024 * 1024, let text = String(data: try Data(contentsOf: temporary), encoding: .utf8) else {
                    throw LinkError.nothingFound
                }
                return try list(LinkParser.files(inPage: text, base: response.url ?? url))
            }
            return .file(try stage(temporary, name: response.suggestedFilename ?? url.lastPathComponent))
        }
    }

    static func download(_ file: RemoteFile) async throws -> URL {
        let (temporary, response) = try await URLSession.shared.download(from: file.url)
        try check(response)
        return try stage(temporary, name: file.name)
    }

    private static func list(_ files: [RemoteFile]) throws -> Result {
        guard !files.isEmpty else { throw LinkError.nothingFound }
        return .list(files)
    }

    private static func data(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        try check(response)
        return data
    }

    private static func check(_ response: URLResponse) throws {
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LinkError.failed }
    }

    /// Moves a download into its own staging folder, which the importer cleans up.
    private static func stage(_ temporary: URL, name: String) throws -> URL {
        var name = PathSafety.safeFileName(name) ?? "download"
        let known = (name as NSString).pathExtension.lowercased()
        // Share links often lose the extension; the content still tells what it is.
        if !AudioFormat.supportedExtensions.contains(known) && known != "zip" {
            if let format = AudioFormat.sniff(fileAt: temporary) { name += "." + format.preferredExtension }
            else if let head = try? FileHandle(forReadingFrom: temporary).read(upToCount: 2), head == Data("PK".utf8) { name += ".zip" }
        }
        let folder = Storage.staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(name)
        try FileManager.default.moveItem(at: temporary, to: target)
        return target
    }
}
