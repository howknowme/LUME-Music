import Foundation

/// Authentication and admission rules of one Wi-Fi Transfer session.
public struct TransferSession: Sendable {
    public static let lifetime: TimeInterval = 30 * 60
    public static let maxAttempts = 5
    public static let maxFileBytes: Int64 = 2 * 1024 * 1024 * 1024
    /// Space that must remain free on the device after an upload.
    public static let reservedBytes: Int64 = 300 * 1024 * 1024

    public let code: String
    public let expires: Date
    private let token: String
    private var codeUsed = false
    public private(set) var failedAttempts = 0

    public init(now: Date = Date()) {
        var g = SystemRandomNumberGenerator()
        code = String(format: "%06d", Int.random(in: 0...999_999, using: &g))
        token = (0..<4).map { _ in String(UInt64.random(in: .min ... .max, using: &g), radix: 16) }.joined()
        expires = now.addingTimeInterval(Self.lifetime)
    }

    public func isExpired(now: Date = Date()) -> Bool { now >= expires }
    public var isLocked: Bool { failedAttempts >= Self.maxAttempts }

    public enum AuthResult: Equatable, Sendable {
        case token(String)
        case wrongCode, locked, expired, alreadyUsed
    }

    /// The code works once: the first browser to present it owns the session.
    public mutating func authenticate(code attempt: String, now: Date = Date()) -> AuthResult {
        if isExpired(now: now) { return .expired }
        if isLocked { return .locked }
        guard attempt == code else {
            failedAttempts += 1
            return isLocked ? .locked : .wrongCode
        }
        if codeUsed { return .alreadyUsed }
        codeUsed = true
        return .token(token)
    }

    public func isAuthorized(_ head: HTTPRequestHead, now: Date = Date()) -> Bool {
        !isExpired(now: now) && codeUsed && head.headers["x-lume-token"] == token
    }

    public enum UploadDecision: Equatable, Sendable {
        case accept(fileName: String)
        case reject(status: Int, reason: String)
    }

    public static let acceptedSidecars: Set<String> = ["lrc", "txt", "m3u", "m3u8", "zip"]

    public func admit(_ head: HTTPRequestHead, freeBytes: Int64, now: Date = Date()) -> UploadDecision {
        guard isAuthorized(head, now: now) else { return .reject(status: 401, reason: "unauthorized") }
        guard let raw = head.query["name"], let name = PathSafety.safeFileName(raw) else {
            return .reject(status: 400, reason: "bad_name")
        }
        let ext = (name as NSString).pathExtension.lowercased()
        guard AudioFormat.supportedExtensions.contains(ext) || Self.acceptedSidecars.contains(ext) else {
            return .reject(status: 415, reason: "unsupported")
        }
        guard head.headers["content-length"] != nil, head.contentLength > 0 else { return .reject(status: 411, reason: "empty") }
        guard head.contentLength <= Self.maxFileBytes else { return .reject(status: 413, reason: "too_large") }
        guard freeBytes - head.contentLength >= Self.reservedBytes else { return .reject(status: 507, reason: "no_space") }
        return .accept(fileName: name)
    }
}
