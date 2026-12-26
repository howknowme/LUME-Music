import Foundation

public struct HTTPRequestHead: Equatable, Sendable {
    public var method: String
    public var path: String
    public var query: [String: String]
    /// Header names are lowercased.
    public var headers: [String: String]
    public var contentLength: Int64 { Int64(headers["content-length"] ?? "") ?? 0 }

    public static let maxHeadBytes = 16 * 1024

    public enum ParseResult: Equatable, Sendable {
        case incomplete
        case invalid
        /// The head and the number of bytes it occupied.
        case complete(HTTPRequestHead, consumed: Int)
    }

    public static func parse(_ data: Data) -> ParseResult {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxHeadBytes ? .invalid : .incomplete
        }
        let consumed = data.distance(from: data.startIndex, to: end.upperBound)
        guard consumed <= maxHeadBytes,
              let text = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .invalid }
        var lines = text.components(separatedBy: "\r\n")
        let request = lines.removeFirst().split(separator: " ")
        guard request.count == 3, request[2].hasPrefix("HTTP/1.") else { return .invalid }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon].lowercased()
            // Conflicting lengths are a request-smuggling vector.
            if name == "content-length" && headers[name] != nil { return .invalid }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if let length = headers["content-length"], (Int64(length) ?? -1) < 0 { return .invalid }
        let target = request[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var query: [String: String] = [:]
        if target.count == 2 {
            for pair in target[1].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let value = kv.count == 2 ? String(kv[1]) : ""
                query[String(kv[0])] = value.removingPercentEncoding ?? value
            }
        }
        let head = HTTPRequestHead(method: String(request[0]).uppercased(), path: String(target[0]), query: query, headers: headers)
        return .complete(head, consumed: consumed)
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    public var contentType: String
    public var body: Data

    public init(status: Int, contentType: String, body: Data) {
        self.status = status
        self.contentType = contentType
        self.body = body
    }

    public static func json(_ status: Int, _ object: [String: String]) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        return HTTPResponse(status: status, contentType: "application/json", body: data)
    }

    public var serialized: Data {
        let reasons = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                       408: "Request Timeout", 411: "Length Required", 413: "Payload Too Large",
                       415: "Unsupported Media Type", 429: "Too Many Requests", 500: "Internal Server Error", 507: "Insufficient Storage"]
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "Error")\r\n"
        head += "Content-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n"
        head += "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n"
        head += "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src data:\r\n\r\n"
        return Data(head.utf8) + body
    }
}
