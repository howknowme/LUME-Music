import Foundation

public enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off, all, one
    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// The playback order. `items` is the order actually played; `original` restores it after shuffle.
public struct PlaybackQueue: Codable, Equatable, Sendable {
    public private(set) var items: [UUID] = []
    private var original: [UUID] = []
    public private(set) var index: Int = 0
    public private(set) var isShuffled = false
    public var repeatMode: RepeatMode = .off

    public init() {}

    public var isEmpty: Bool { items.isEmpty }
    public var current: UUID? { items.indices.contains(index) ? items[index] : nil }
    public var upNext: [UUID] { index + 1 < items.count ? Array(items[(index + 1)...]) : [] }
    public var played: [UUID] { Array(items.prefix(max(0, index))) }

    /// Replaces the queue. With shuffle on, the start item plays first.
    public mutating func load<G: RandomNumberGenerator>(_ ids: [UUID], startAt: Int = 0, shuffle: Bool, using generator: inout G) {
        original = ids
        items = ids
        index = ids.isEmpty ? 0 : min(max(startAt, 0), ids.count - 1)
        isShuffled = false
        if shuffle { setShuffle(true, using: &generator) }
    }

    public mutating func load(_ ids: [UUID], startAt: Int = 0, shuffle: Bool = false) {
        var g = SystemRandomNumberGenerator()
        load(ids, startAt: startAt, shuffle: shuffle, using: &g)
    }

    public mutating func setShuffle<G: RandomNumberGenerator>(_ on: Bool, using generator: inout G) {
        guard on != isShuffled else { return }
        isShuffled = on
        guard let playing = current else { return }
        if on {
            var rest = items
            rest.remove(at: index)
            rest.shuffle(using: &generator)
            items = [playing] + rest
            index = 0
        } else {
            items = original
            index = items.firstIndex(of: playing) ?? 0
        }
    }

    public mutating func setShuffle(_ on: Bool) {
        var g = SystemRandomNumberGenerator()
        setShuffle(on, using: &g)
    }

    /// The index that follows. `automatic` honours repeat-one; a manual skip does not.
    public func nextIndex(automatic: Bool) -> Int? {
        guard !items.isEmpty else { return nil }
        if automatic && repeatMode == .one { return index }
        if index + 1 < items.count { return index + 1 }
        return repeatMode == .off ? nil : 0
    }

    public func peekNext(automatic: Bool = true) -> UUID? { nextIndex(automatic: automatic).map { items[$0] } }

    @discardableResult
    public mutating func advance(automatic: Bool) -> UUID? {
        guard let n = nextIndex(automatic: automatic) else { return nil }
        index = n
        return current
    }

    @discardableResult
    public mutating func goBack() -> UUID? {
        guard !items.isEmpty else { return nil }
        if index > 0 { index -= 1 } else if repeatMode != .off { index = items.count - 1 }
        return current
    }

    @discardableResult
    public mutating func jump(to position: Int) -> UUID? {
        guard items.indices.contains(position) else { return nil }
        index = position
        return current
    }

    public mutating func playNext(_ id: UUID) {
        items.insert(id, at: items.isEmpty ? 0 : index + 1)
        original.append(id)
    }

    public mutating func append(_ id: UUID) {
        items.append(id)
        original.append(id)
    }

    /// Reorders the "up next" part; offsets are relative to `upNext`, like SwiftUI's onMove.
    public mutating func moveUpNext(from source: IndexSet, to destination: Int) {
        var tail = upNext
        guard source.allSatisfy({ tail.indices.contains($0) }), destination >= 0, destination <= tail.count else { return }
        let moving = source.map { tail[$0] }
        var insertAt = destination
        for i in source.sorted(by: >) {
            tail.remove(at: i)
            if i < destination { insertAt -= 1 }
        }
        tail.insert(contentsOf: moving, at: insertAt)
        items = Array(items.prefix(index + 1)) + tail
    }

    public mutating func removeUpNext(at offset: Int) {
        let position = index + 1 + offset
        guard items.indices.contains(position) else { return }
        let id = items.remove(at: position)
        if let o = original.firstIndex(of: id) { original.remove(at: o) }
    }

    /// Drops every occurrence of a deleted track.
    public mutating func purge(_ id: UUID) {
        let before = items.prefix(index).filter { $0 == id }.count
        items.removeAll { $0 == id }
        original.removeAll { $0 == id }
        index = items.isEmpty ? 0 : min(index - before, items.count - 1)
    }
}
