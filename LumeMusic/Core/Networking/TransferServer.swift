import Foundation
import LumeCore
import Network
import Observation
import UIKit

/// A small HTTP server on the local network. It runs only while the Transfer screen is open.
@MainActor @Observable
final class TransferServer {
    struct Received: Identifiable {
        let id = UUID()
        let name: String
        let bytes: Int64
    }

    private(set) var address: String?
    private(set) var code = ""
    private(set) var expires = Date()
    private(set) var received: [Received] = []
    private(set) var errorMessage: String?
    private(set) var isRunning = false

    @ObservationIgnored private let importer: Importer
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var session = TransferSession()
    @ObservationIgnored private var connections: [ObjectIdentifier: TransferConnection] = [:]
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var observer: NSObjectProtocol?

    init(importer: Importer) { self.importer = importer }

    func start(port: UInt16 = 8080) {
        stop()
        session = TransferSession()
        code = session.code
        expires = session.expires
        received = []
        errorMessage = nil
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.prohibitedInterfaceTypes = [.cellular]
            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port) ?? .any)
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in self?.listenerChanged(state, requestedPort: port) }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.start(queue: .main)
            self.listener = listener
            isRunning = true
            UIApplication.shared.isIdleTimerDisabled = true
        } catch {
            errorMessage = L("Could not start the server")
        }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TransferSession.lifetime))
            if !Task.isCancelled { self?.stop() }
        }
        // iOS suspends the app in the background, so the session ends there.
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.close() }
        connections = [:]
        expiry?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        isRunning = false
        address = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func listenerChanged(_ state: NWListener.State, requestedPort: UInt16) {
        switch state {
        case .ready:
            guard let port = listener?.port?.rawValue else { return }
            if let ip = Self.localIPAddress() {
                address = "http://\(ip):\(port)"
            } else {
                errorMessage = L("Connect the iPhone to Wi-Fi")
            }
        case .failed:
            // The port is taken: let the system choose one.
            if requestedPort != 0 { start(port: 0) } else { errorMessage = L("Could not start the server") }
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < 8 else {
            connection.cancel()
            return
        }
        let handler = TransferConnection(connection: connection, server: self)
        connections[ObjectIdentifier(handler)] = handler
        handler.start()
    }

    fileprivate func finished(_ handler: TransferConnection) {
        connections[ObjectIdentifier(handler)] = nil
    }

    // MARK: Routing

    enum Route {
        case reply(HTTPResponse)
        case upload(fileName: String, folder: String)
    }

    func route(_ head: HTTPRequestHead) -> Route {
        switch (head.method, head.path) {
        case ("GET", "/"):
            let url = Bundle.main.url(forResource: "transfer", withExtension: "html")
            let body = url.flatMap { try? Data(contentsOf: $0) } ?? Data()
            return .reply(HTTPResponse(status: 200, contentType: "text/html; charset=utf-8", body: body))
        case ("POST", "/auth"):
            switch session.authenticate(code: head.query["code"] ?? "") {
            case .token(let token): return .reply(.json(200, ["token": token]))
            case .wrongCode: return .reply(.json(401, ["error": "wrong_code"]))
            case .locked: return .reply(.json(429, ["error": "locked"]))
            case .expired: return .reply(.json(403, ["error": "expired"]))
            case .alreadyUsed: return .reply(.json(403, ["error": "used"]))
            }
        case ("POST", "/upload"):
            switch session.admit(head, freeBytes: Storage.freeSpace) {
            case .accept(let name):
                let folder = head.query["folder"].flatMap { PathSafety.safeFileName($0) } ?? ""
                return .upload(fileName: name, folder: folder)
            case .reject(let status, let reason):
                return .reply(.json(status, ["error": reason]))
            }
        default:
            return .reply(.json(404, ["error": "not_found"]))
        }
    }

    /// Verifies the real type of an uploaded file and hands it to the importer.
    fileprivate func completeUpload(_ file: URL, folder: String) -> HTTPResponse {
        let ext = file.pathExtension.lowercased()
        if AudioFormat.supportedExtensions.contains(ext) && AudioFormat.sniff(fileAt: file) == nil {
            try? FileManager.default.removeItem(at: file)
            return .json(415, ["error": "not_audio"])
        }
        let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        received.append(Received(name: file.lastPathComponent, bytes: size))
        // The importer expands a directory, which keeps the folder name for the library.
        var root = file.deletingLastPathComponent()
        if folder.isEmpty { root = file }
        importer.start([root])
        return .json(200, ["ok": "1"])
    }

    static func localIPAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        var fallback: String?
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if name == "en0" { return ip }
            fallback = fallback ?? ip
        }
        return fallback
    }
}

/// One request per connection; upload bodies are streamed to disk.
@MainActor
private final class TransferConnection {
    private let connection: NWConnection
    private weak var server: TransferServer?
    private var buffer = Data()
    private var head: HTTPRequestHead?
    private var file: FileHandle?
    private var fileURL: URL?
    private var folder = ""
    private var remaining: Int64 = 0
    private var idle: Task<Void, Never>?
    private var closed = false

    init(connection: NWConnection, server: TransferServer) {
        self.connection = connection
        self.server = server
    }

    func start() {
        connection.start(queue: .main)
        receive()
    }

    func close() {
        guard !closed else { return }
        closed = true
        idle?.cancel()
        try? file?.close()
        // An interrupted upload leaves nothing behind.
        if remaining > 0, let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        connection.cancel()
        server?.finished(self)
    }

    private func receive() {
        idle?.cancel()
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { self?.close() }
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated { self?.consume(data, complete: complete, failed: error != nil) }
        }
    }

    private func consume(_ data: Data?, complete: Bool, failed: Bool) {
        guard !closed else { return }
        if let data, !data.isEmpty {
            if head == nil {
                buffer.append(data)
                switch HTTPRequestHead.parse(buffer) {
                case .incomplete:
                    break
                case .invalid:
                    send(.json(400, ["error": "bad_request"]))
                    return
                case .complete(let parsed, let consumed):
                    head = parsed
                    let rest = Data(buffer.dropFirst(consumed))
                    buffer = Data()
                    if handle(parsed) { write(rest) }
                    if closed || file == nil { return }
                }
            } else {
                write(data)
            }
        }
        if closed { return }
        // Once a response is being sent, its completion closes the connection.
        if head == nil || remaining > 0 {
            if complete || failed { close() } else { receive() }
        }
    }

    /// Returns true when a request body should follow.
    private func handle(_ head: HTTPRequestHead) -> Bool {
        guard let server else {
            close()
            return false
        }
        switch server.route(head) {
        case .reply(let response):
            send(response)
            return false
        case .upload(let name, let folderName):
            let directory = Storage.staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let target = (folderName.isEmpty ? directory : directory.appendingPathComponent(folderName, isDirectory: true))
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                let url = target.appendingPathComponent(name)
                guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw ImportFailure.copyFailed }
                file = try FileHandle(forWritingTo: url)
                fileURL = url
                folder = folderName
                remaining = head.contentLength
                return true
            } catch {
                send(.json(500, ["error": "write_failed"]))
                return false
            }
        }
    }

    private func write(_ data: Data) {
        guard let file, let fileURL, remaining > 0 else { return }
        let chunk = data.prefix(Int(min(Int64(data.count), remaining)))
        do {
            try file.write(contentsOf: chunk)
        } catch {
            send(.json(507, ["error": "no_space"]))
            return
        }
        remaining -= Int64(chunk.count)
        if remaining == 0 {
            try? file.close()
            let response = server?.completeUpload(fileURL, folder: folder) ?? .json(500, ["error": "stopped"])
            send(response)
        }
    }

    private func send(_ response: HTTPResponse) {
        connection.send(content: response.serialized, isComplete: true, completion: .contentProcessed { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        })
    }
}
