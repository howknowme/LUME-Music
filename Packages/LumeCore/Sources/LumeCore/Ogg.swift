import Foundation

public enum OggError: Error, Equatable {
    case notOgg, truncated, unsupported(String), writeFailed
}

/// Reassembles the packets of the first logical stream in an Ogg file.
struct OggPacketReader {
    private let handle: FileHandle
    private var serial: UInt32?
    private var pending: [Data] = []
    private var partial = Data()
    private(set) var lastGranule: Int64 = 0

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
    }

    mutating func nextPacket() throws -> Data? {
        while pending.isEmpty {
            guard try readPage() else { return nil }
        }
        return pending.removeFirst()
    }

    private mutating func readPage() throws -> Bool {
        guard let header = try handle.read(upToCount: 27), !header.isEmpty else { return false }
        let h = [UInt8](header)
        guard h.count == 27, h.starts(with: Array("OggS".utf8)) else { throw OggError.notOgg }
        var granule: UInt64 = 0
        for i in 0..<8 { granule |= UInt64(h[6 + i]) << (8 * i) }
        let pageSerial = UInt32(h[14]) | UInt32(h[15]) << 8 | UInt32(h[16]) << 16 | UInt32(h[17]) << 24
        let segments = Int(h[26])
        let table = [UInt8](try handle.read(upToCount: segments) ?? Data())
        guard table.count == segments else { throw OggError.truncated }
        let size = table.reduce(0) { $0 + Int($1) }
        let body = size > 0 ? (try handle.read(upToCount: size) ?? Data()) : Data()
        guard body.count == size else { throw OggError.truncated }
        if serial == nil { serial = pageSerial }
        guard serial == pageSerial else { return true }
        if Int64(bitPattern: granule) >= 0 { lastGranule = Int64(bitPattern: granule) }
        // A page that does not continue a packet drops any stale partial data.
        if h[5] & 0x01 == 0 { partial = Data() }
        var at = body.startIndex
        for length in table {
            let end = at + Int(length)
            partial.append(body[at..<end])
            at = end
            if length < 255 {
                pending.append(partial)
                partial = Data()
            }
        }
        return true
    }
}

/// Repackages Ogg Opus into a CAF file without re-encoding, so Core Audio can decode it.
public enum OpusRemuxer {
    /// Samples (at 48 kHz) in one Opus packet, from its TOC byte.
    static func frameCount(of packet: Data) -> Int? {
        guard let toc = packet.first else { return nil }
        let config = Int(toc >> 3)
        let perFrame: Int
        if config < 12 { perFrame = [480, 960, 1920, 2880][config % 4] }
        else if config < 16 { perFrame = [480, 960][config % 2] }
        else { perFrame = [120, 240, 480, 960][config % 4] }
        switch toc & 3 {
        case 0: return perFrame
        case 1, 2: return perFrame * 2
        default:
            guard packet.count >= 2 else { return nil }
            return perFrame * Int(packet[packet.startIndex + 1] & 0x3F)
        }
    }

    /// Writes `destination` and returns the number of audible frames at 48 kHz.
    @discardableResult
    public static func remux(source: URL, destination: URL) throws -> Int64 {
        var reader = try OggPacketReader(url: source)
        guard let head = try reader.nextPacket(), head.count >= 19, head.starts(with: Array("OpusHead".utf8)) else {
            throw OggError.unsupported("missing OpusHead")
        }
        let h = [UInt8](head)
        let channels = Int(h[9])
        let preSkip = Int(h[10]) | Int(h[11]) << 8
        guard (1...2).contains(channels), h[18] == 0 else { throw OggError.unsupported("only mono and stereo Opus") }
        guard try reader.nextPacket() != nil else { throw OggError.truncated }  // OpusTags

        var audio = Data()
        var sizes: [Int] = []
        var durations: [Int] = []
        while let packet = try reader.nextPacket() {
            if packet.isEmpty { continue }
            guard let frames = frameCount(of: packet), frames > 0 else { throw OggError.unsupported("bad Opus packet") }
            audio.append(packet)
            sizes.append(packet.count)
            durations.append(frames)
        }
        guard let framesPerPacket = durations.first else { throw OggError.truncated }
        // CAF declares one duration per packet unless it is written into the packet table.
        let constant = durations.dropLast().allSatisfy { $0 == framesPerPacket }
        let total = durations.reduce(0, +)
        let end = reader.lastGranule > 0 ? min(Int(reader.lastGranule), total) : total
        let valid = max(0, end - preSkip)

        var out = Data()
        func be<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.bigEndian) { out.append(contentsOf: $0) } }
        func chunk(_ type: String, size: Int) {
            out.append(contentsOf: Array(type.utf8))
            be(Int64(size))
        }
        out.append(contentsOf: Array("caff".utf8))
        be(UInt16(1))
        be(UInt16(0))

        chunk("desc", size: 32)
        be(Double(48000).bitPattern)
        out.append(contentsOf: Array("opus".utf8))
        be(UInt32(0))
        be(UInt32(0))  // bytes per packet: variable
        be(UInt32(constant ? framesPerPacket : 0))
        be(UInt32(channels))
        be(UInt32(0))

        chunk("chan", size: 12)
        be(UInt32(channels == 1 ? (100 << 16 | 1) : (101 << 16 | 2)))  // mono / stereo layout tag
        be(UInt32(0))
        be(UInt32(0))

        chunk("kuki", size: head.count)
        out.append(head)

        chunk("data", size: audio.count + 4)
        be(UInt32(0))
        out.append(audio)

        var table = Data()
        func varint(_ value: Int) {
            var bytes = [UInt8(value & 0x7F)]
            var v = value >> 7
            while v > 0 {
                bytes.insert(UInt8(v & 0x7F) | 0x80, at: 0)
                v >>= 7
            }
            table.append(contentsOf: bytes)
        }
        for (i, size) in sizes.enumerated() {
            varint(size)
            if !constant { varint(durations[i]) }
        }
        chunk("pakt", size: 24 + table.count)
        be(Int64(sizes.count))
        be(Int64(valid))
        be(Int32(preSkip))
        be(Int32(max(0, total - preSkip - valid)))
        out.append(table)

        try out.write(to: destination, options: .atomic)
        return Int64(valid)
    }
}
